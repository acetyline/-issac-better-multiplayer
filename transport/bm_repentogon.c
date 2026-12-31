#include <windows.h>
#include <stdio.h>
#include <string.h>
#include "bm_repentogon.h"
#include "bm_rgon_guard.h"
#include "bm_game_build.h"
#include "bm_room_recovery.h"
#include "bm_friends.h"

// REPENTOGON 1.1.3a, published J273 Manager, OptionsConfig and ModEntry layouts.
enum {
    STEAM_IMPORTS = 0x6aa79c, MANAGER = 0x7e4a1c, MODS = 0x2a3bc, MODS_ENABLED = 0x2a178 + 0x51,
    ONLINE_CURSOR = 0x4c39ba, ONLINE_CHOICE = 0x4c3aa8, ONLINE_RENDER = 0x4c3c40,
    BACK_LAYER = 0x4c3c82, GET_LAYER = 0x6c50, GET_POSITION = 0x6620,
    DOODLE = 0x4c3eed, BACK_BUTTON = 0x4c3f82, DESCRIPTION = 0x4c44f9,
    DOODLE_BRANCH = 0x4c3da4, BACK_BRANCH = 0x4c3f74, DESCRIPTION_BRANCH = 0x4c44eb,
    JOIN = 0x4e8130, CHECK_MODS = 0x4eaa30, JOIN_CHECK = 0x4e8162, MENU_CHECK = 0x559911,
    START_A = 0x4c8c32, START_B = 0x4c8c96, START = 0x4cb4f0
};

static uint8_t *game;
static bool active, attempted, profile_ready;
static bool (*start_ready)(void);
static void (*menu_log)(const char *);
typedef void *(__thiscall *MenuLookup)(void *, const char *);
static MenuLookup get_layer, get_position;

static bool release_version(const WCHAR *module, const char *export_name)
{
    HMODULE library = GetModuleHandleW(module);
    if (!library)
        return false;
    const char *const *version = (const char *const *)(void *)GetProcAddress(library, export_name);
    return version && *version && !strcmp(*version, "1.1.3a");
}

bool bm_repentogon_init(const BmSteamImport *imports, unsigned count)
{
    uint8_t *image = (uint8_t *)GetModuleHandleW(NULL);
    const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)image;
    if (dos->e_lfanew != 0x138)
        return false;
    const IMAGE_NT_HEADERS32 *pe = (const IMAGE_NT_HEADERS32 *)(image + dos->e_lfanew);
    if (pe->FileHeader.TimeDateStamp != 0x68154d8d || pe->OptionalHeader.SizeOfImage != 0x88d000 ||
        memcmp(image + 0x728f7c, "J273", 5) || !release_version(L"libzhl.dll", "__ZHL_VERSION") ||
        !release_version(L"zhlLoader.dll", "__ZHL_LOADER_VERSION") || count != 10)
        return false;

    HMODULE steam = GetModuleHandleW(L"steam_api.dll");
    void **slots = (void **)(image + STEAM_IMPORTS);
    for (unsigned i = 0; i < count; ++i)
        if (!steam || !slots[i] || slots[i] != (void *)GetProcAddress(steam, imports[i].name))
            return false;

    DWORD access, unused;
    if (!VirtualProtect(slots, count * sizeof(void *), PAGE_READWRITE, &access))
        return false;
    game = image;
    for (unsigned i = 0; i < count; ++i)
        slots[i] = imports[i].address;
    VirtualProtect(slots, count * sizeof(void *), access, &unused);
    return true;
}

typedef struct {
    union { const char *heap; char small[16]; };
    uint32_t length, capacity;
} ModString;
typedef struct {
    ModString directory, name, resources, content, data, version, id;
    uint8_t other[0xfc - 0xa8];
    bool enabled, loaded;
} ModEntry;
_Static_assert(offsetof(ModEntry, loaded) == 0xfd && offsetof(ModEntry, id) == 0x90, "J273 mod entry");

static bool append_field(char **out, size_t *left, const ModString *field)
{
    if (field->length > field->capacity || field->length > 1024 || *left <= field->length)
        return false;
    const char *text = field->capacity < 16 ? field->small : field->heap;
    if (!text || memchr(text, 0, field->length))
        return false;
    int n = snprintf(*out, *left, "%u:%.*s", field->length, (int)field->length, text);
    if (n < 0 || (size_t)n >= *left)
        return false;
    *out += n;
    *left -= n;
    return true;
}

bool bm_repentogon_roster(char *out, size_t capacity)
{
    uint8_t *manager = game ? *(uint8_t **)(game + MANAGER) : NULL;
    if (!manager || capacity < 3)
        return false;
    *out++ = manager[MODS_ENABLED] ? '1' : '0';
    *out = 0;
    --capacity;
    ModEntry ***list = (ModEntry ***)(manager + MODS);
    uintptr_t bytes = (uintptr_t)list[1] - (uintptr_t)list[0];
    if (bytes > 4096 * sizeof(void *) || bytes % sizeof(void *) || (bytes && !list[0]))
        return false;
    for (unsigned i = 0; i < bytes / sizeof(void *); ++i) {
        const ModEntry *mod = list[0][i];
        if (!mod || !mod->loaded)
            continue;
        if (mod->id.length == 10 && mod->id.capacity == 15 && !memcmp(mod->id.small, "3127536138", 10))
            continue;
        const bool local = !mod->id.length || (mod->id.length == 1 && mod->id.capacity == 15 && mod->id.small[0] == '0');
        const ModString *key = local ? &mod->directory : &mod->id;
        if (!key->length || !append_field(&out, &capacity, key) || !append_field(&out, &capacity, &mod->version))
            return false;
    }
    return true;
}

void bm_repentogon_room(uint64_t lobby)
{
    bm_rgon_guard_room(active && lobby);
    profile_ready = false;
    if (lobby && !bm_rgon_guard_ready()) {
        bm_friends_notice(BM_NOTICE_GUARD);
        return;
    }
    profile_ready = active && lobby && bm_friends_mark_synced(lobby);
    if (lobby && !profile_ready)
        bm_friends_notice(BM_NOTICE_PROFILE);
}

bool bm_repentogon_profile_ready(void)
{
    return profile_ready && bm_rgon_guard_ready();
}

static void __thiscall start_when_ready(void *menu)
{
    if (start_ready())
        ((void (__thiscall *)(void *))(game + START))(menu);
}

static unsigned __stdcall select_online(unsigned *menu)
{
    unsigned *choice = menu + 0x230 / sizeof(unsigned);
    if (*choice == 1) *choice = 4;
    else if (*choice == 0 || *choice > 4) *choice = 2;
    return *choice;
}

static void *__thiscall online_back_layer(void *sprite, const char *name)
{
    static unsigned char fallback[0x75];
    static bool entered, warned;
    if (!entered && menu_log) {
        entered = true;
        menu_log("J273 online menu render started.\r\n");
    }
    select_online((unsigned *)((uint8_t *)sprite - 4));
    void *layer = get_layer(sprite, name);
    if (layer) return layer;
    if (!warned && menu_log) {
        warned = true;
        menu_log("J273 online menu BackKey layer missing.\r\n");
    }
    // The caller writes the visibility byte at offset 0x74.
    return fallback;
}

static void *__thiscall online_position(void *animation, const char *name)
{
    static float origin[2];
    static unsigned warned;
    void **state = animation;
    void *position = state && state[0] && state[1] && state[3] ? get_position(animation, name) : NULL;
    if (position) return position;
    unsigned bit = !strcmp(name, "Doodle Position") ? 1 : !strcmp(name, "BackButton") ? 2 : 4;
    if (!(warned & bit) && menu_log) {
        char text[112];
        warned |= bit;
        snprintf(text, sizeof(text), "J273 online menu position fallback: %.48s.\r\n", name);
        menu_log(text);
    }
    return origin;
}

static bool __thiscall private_mod_check(void *menu)
{
    const uint8_t *manager = *(uint8_t **)(game + MANAGER);
    // REPENTOGON assigns 3 in ListMods. Friend rooms compare the loaded mods at start.
    if (active && manager && *(const int *)(manager + MODS + 0x2025c) == 3)
        return false;
    return ((bool (__thiscall *)(void *))(game + CHECK_MODS))(menu);
}

static bool menu_layout(void)
{
    return game[ONLINE_CURSOR] == 0xe9 && game[ONLINE_CURSOR + 5] == 0x90 &&
        !memcmp(game + ONLINE_CURSOR + 11, "\xe8\x76\xa7\x12\x00\x84\xc0", 7) &&
        !memcmp(game + ONLINE_CHOICE, "\x8b\x87\x30\x02\x00\x00\x85\xc0", 8) &&
        game[ONLINE_RENDER] == 0xe9 && game[ONLINE_RENDER + 5] == 0x68 &&
        bm_game_call(game, BACK_LAYER, GET_LAYER) && !memcmp(game + BACK_LAYER + 5, "\x88\x58\x74", 3) &&
        bm_game_call(game, DOODLE, GET_POSITION) && bm_game_call(game, BACK_BUTTON, GET_POSITION) &&
        bm_game_call(game, DESCRIPTION, GET_POSITION) &&
        !memcmp(game + DOODLE_BRANCH, "\x0f\x85\x3b\x01\x00\x00\x33\xc0", 8) &&
        !memcmp(game + BACK_BRANCH, "\x75\x04\x33\xc0\xeb\x0d\x68", 7) &&
        !memcmp(game + DESCRIPTION_BRANCH, "\x75\x04\x33\xc0\xeb\x17\x68", 7) &&
        game[JOIN] == 0xe9 && game[JOIN + 5] == 0x68 &&
        !memcmp(game + CHECK_MODS + 0x35, "\x83\xe8\x02\x74\x2a\x83\xe8\x01\x74\x1e", 10) &&
        bm_game_call(game, JOIN_CHECK, CHECK_MODS) && bm_game_call(game, MENU_CHECK, CHECK_MODS) &&
        bm_game_call(game, START_A, START) && bm_game_call(game, START_B, START);
}

static void call_at(unsigned rva, uintptr_t fn)
{
    uint32_t offset = fn - (uintptr_t)(game + rva + 5);
    game[rva] = 0xe8;
    memcpy(game + rva + 1, &offset, 4);
}

static bool open_friends(void)
{
    if (!menu_layout() || !bm_room_item_copy_install())
        return false;

    static const struct { unsigned begin, end; } sites[] = {
        { ONLINE_CURSOR, DESCRIPTION + 5 }, { START_A, START_B + 5 },
        { JOIN, JOIN_CHECK + 5 }, { MENU_CHECK, MENU_CHECK + 5 }
    };
    DWORD access[ARRAYSIZE(sites)], unused;
    unsigned writable = 0;
    while (writable < ARRAYSIZE(sites) &&
           VirtualProtect(game + sites[writable].begin, sites[writable].end - sites[writable].begin,
                          PAGE_EXECUTE_READWRITE, &access[writable]))
        ++writable;
    const bool ready = writable == ARRAYSIZE(sites);
    if (ready) {
        get_layer = (MenuLookup)(game + GET_LAYER);
        get_position = (MenuLookup)(game + GET_POSITION);
        call_at(BACK_LAYER, (uintptr_t)online_back_layer);
        // Route empty animations through the same fallback as missing frames.
        memcpy(game + DOODLE_BRANCH, "\x90\xe9", 2);
        game[BACK_BRANCH] = game[DESCRIPTION_BRANCH] = 0xeb;
        call_at(DOODLE, (uintptr_t)online_position);
        call_at(BACK_BUTTON, (uintptr_t)online_position);
        call_at(DESCRIPTION, (uintptr_t)online_position);
        call_at(START_A, (uintptr_t)start_when_ready);
        call_at(START_B, (uintptr_t)start_when_ready);
        call_at(JOIN_CHECK, (uintptr_t)private_mod_check);
        call_at(MENU_CHECK, (uintptr_t)private_mod_check);
        memcpy(game + JOIN, "\x55\x8b\xec\x6a\xff", 5);
        memcpy(game + ONLINE_RENDER, "\x55\x8b\xec\x6a\xff", 5);
        memcpy(game + ONLINE_CURSOR, "\x6a\x00\x6a\xff\x6a\x16", 6);
        game[ONLINE_CHOICE] = 0x57;
        call_at(ONLINE_CHOICE + 1, (uintptr_t)select_online);
    }
    while (writable) {
        --writable;
        unsigned begin = sites[writable].begin, length = sites[writable].end - begin;
        if (ready) FlushInstructionCache(GetCurrentProcess(), game + begin, length);
        VirtualProtect(game + begin, length, access[writable], &unused);
    }
    return ready;
}

void bm_repentogon_activate(bool (*can_start)(void), void (*report)(const char *))
{
    if (attempted)
        return;
    attempted = true;
    menu_log = report;
    start_ready = can_start;
    active = game && release_version(L"zhlREPENTOGON.dll", "__REPENTOGON_VERSION") &&
        bm_rgon_guard_activate() && open_friends();
    if (active)
        report("REPENTOGON 1.1.3a J273 Friend Match ready.\r\n");
    else {
        report("REPENTOGON version, hooks or menu layout mismatch.\r\n");
        MessageBoxW(NULL, L"忏悔龙好友联机入口初始化失败，请核对 1.1.3a 版本和插件，详见 bettermultiplayer-rgon.log。",
                    L"Better Multiplayer", MB_OK | MB_ICONINFORMATION);
    }
}
