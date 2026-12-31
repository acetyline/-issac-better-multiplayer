#include <windows.h>
#include "bm_game_build.h"
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "bm_goodtrip.h"
#include "bm_runtime.h"

#define PACK_ACTION BM_GAME_RVA(0x50ebf2, 0x50f0e2, 0x5155e2, 0x5157b2)
#define UNPACK_ACTION BM_GAME_RVA(0x523563, 0x523a73, 0x52a053, 0x52a243)
#define NATIVE_ACTION BM_GAME_RVA(0x50ee10, 0x50f300, 0x515800, 0x5159d0)
#define SCRIPT_CALL BM_GAME_RVA(0x47851b, 0x47867b, 0x47edcb, 0x47f00b)
#define LUA_PCALL_IMPORT BM_GAME_RVA(0x73a43c, 0x73b43c, 0x74343c, 0x74343c)
#define LUA_UNREF_IMPORT BM_GAME_RVA(0x73a380, 0x73b380, 0x743380, 0x743380)
#define LUA_CLOSE_IMPORT BM_GAME_RVA(0x73a3a0, 0x73b3a0, 0x7433a0, 0x7433a0)
#define SCRIPT_PATH BM_GAME_RVA(0x85d350, 0x85e350, 0x867470, 0x867470)
#define PROFILE_STEAM_ID BM_GAME_RVA(0x63d410, 0x63daa0, 0x645690, 0x645890)

enum {
    DEVICE_PROFILE = 0x370, DEVICE_PRESSED = 0x30,
    MAP_ACTION = 13, SPARE_FLAG = 1 << 15, NO_WIRE_BIT = 255, ROLE_HOST = 1,
    NATIVE_CONTROL_BITS = 3, WIRE_START = 64, WIRE_NEXT = 32, WIRE_FRAMES = 3,
    GRID_COUNT = 13 * 13, ITEM_BASE = GRID_COUNT * GRID_COUNT, ITEM_MAX = 732
};

typedef struct lua_State Lua;
typedef int (__cdecl *LuaFunction)(Lua *);
typedef int (__cdecl *LuaContinuation)(Lua *, int, intptr_t);
static int (__cdecl *lua_load)(Lua *, const char *, size_t, const char *, const char *);
static int (__cdecl *lua_top)(Lua *);
static void (__cdecl *lua_reset_top)(Lua *, int);
static void (__cdecl *lua_copy)(Lua *, int, int);
static void (__cdecl *lua_push_function)(Lua *, LuaFunction, int);
static void (__cdecl *lua_push_integer)(Lua *, int64_t);
static void (__cdecl *lua_push_bool)(Lua *, int);
static int64_t (__cdecl *lua_integer)(Lua *, int, int *);
static const char *(__cdecl *lua_string)(Lua *, int, size_t *);
static int (__cdecl *lua_check_stack)(Lua *, int);
static int (__cdecl *lua_getglobal)(Lua *, const char *);
static int (__cdecl *lua_getfield)(Lua *, int, const char *);
static void (__cdecl *lua_setfield)(Lua *, int, const char *);

static int (__fastcall *native_action_bit)(unsigned);
static uint64_t (__thiscall *profile_steam_id)(const void *);
static int (*friend_room_role)(void);
static uint64_t (*friend_room_owner)(void);
static void (*report)(const char *);
static const uint8_t *script_path;
static const uint8_t *const *net_state;
static int (__cdecl *const *stock_pcall)(Lua *, int, int, int, intptr_t, LuaContinuation);
static void (__cdecl *stock_lua_unref)(Lua *, int, int);
static void (__cdecl *stock_lua_close)(Lua *);
static Lua *live_lua_state;
static bool mod_scripts_failed, minimap_ready;
static bool installed, initialized, rng_initialized, desync_guard_initialized, goodtrip_plus_loaded, timemachine_ready = true;

static const char companion[] = {
#embed "goodtrip.lua"
};
static const char shared_rng[] = {
#embed "shared_rng.lua" suffix(,)
    '\n',
#embed "challenge45_guard.lua" suffix(,)
    '\n',
#embed "reverie_guard.lua"
};
static const char desync_guard[] = {
#embed "desync_guard.lua"
};

static const unsigned char gt_asset_minimap0_anm2[] = {
#embed "goodtrip_assets/minimap0.anm2"
};
static const unsigned char gt_asset_minimap0_png[] = {
#embed "goodtrip_assets/minimap0.png"
};
static const unsigned char gt_asset_ui_anm2[] = {
#embed "goodtrip_assets/gt_ui.anm2"
};
static const unsigned char gt_asset_ui1_png[] = {
#embed "goodtrip_assets/gt_ui1.png"
};
static const unsigned char gt_asset_select_png[] = {
#embed "goodtrip_assets/select.png"
};
static const unsigned char gt_asset_exit_anm2[] = {
#embed "goodtrip_assets/gt_exit.anm2"
};
static const unsigned char gt_asset_exit_png[] = {
#embed "goodtrip_assets/gt_exit.png"
};

static void extract_goodtrip_assets(void)
{
    static const struct {
        const WCHAR *name;
        const unsigned char *data;
        size_t size;
    } assets[] = {
        { L"minimap0.anm2", gt_asset_minimap0_anm2, sizeof(gt_asset_minimap0_anm2) },
        { L"minimap0.png", gt_asset_minimap0_png, sizeof(gt_asset_minimap0_png) },
        { L"gt_ui.anm2", gt_asset_ui_anm2, sizeof(gt_asset_ui_anm2) },
        { L"gt_ui1.png", gt_asset_ui1_png, sizeof(gt_asset_ui1_png) },
        { L"select.png", gt_asset_select_png, sizeof(gt_asset_select_png) },
        { L"gt_exit.anm2", gt_asset_exit_anm2, sizeof(gt_asset_exit_anm2) },
        { L"gt_exit.png", gt_asset_exit_png, sizeof(gt_asset_exit_png) }
    };

    WCHAR root[1024];
    const DWORD count = GetModuleFileNameW(NULL, root, ARRAYSIZE(root));
    if (!count || count >= ARRAYSIZE(root) - 64)
        return;
    WCHAR *slash = wcsrchr(root, L'\\');
    if (!slash)
        return;
    slash[1] = L'\0';

    WCHAR dir[1024];
    if (_snwprintf(dir, ARRAYSIZE(dir), L"%lsresources", root) < 0)
        return;
    CreateDirectoryW(dir, NULL);
    if (_snwprintf(dir, ARRAYSIZE(dir), L"%lsresources\\bm_goodtrip", root) < 0)
        return;
    CreateDirectoryW(dir, NULL);

    for (size_t i = 0; i < ARRAYSIZE(assets); ++i) {
        WCHAR file_path[1024];
        if (_snwprintf(file_path, ARRAYSIZE(file_path), L"%ls\\%ls", dir, assets[i].name) < 0)
            continue;
        FILE *in = _wfopen(file_path, L"rb");
        if (in) {
            unsigned char block[4096];
            size_t pos = 0;
            while (pos < assets[i].size) {
                size_t count = assets[i].size - pos;
                if (count > sizeof(block)) count = sizeof(block);
                if (fread(block, 1, count, in) != count || memcmp(block, assets[i].data + pos, count))
                    break;
                pos += count;
            }
            const bool matches = pos == assets[i].size && fgetc(in) == EOF && !ferror(in);
            fclose(in);
            if (matches) continue;
        }
        FILE *out = _wfopen(file_path, L"wb");
        if (!out)
            continue;
        fwrite(assets[i].data, 1, assets[i].size, out);
        fclose(out);
    }
}

/* J511 carries these fields in both the local and remote lockstep input queues. */
typedef struct {
    uint32_t number;
    uint16_t flags;
    uint16_t analog[4];
    uint8_t menu, control;
} FrameInput;

_Static_assert(sizeof(FrameInput) == 16 && offsetof(FrameInput, control) == 15, "J511 input layout");

static struct {
    const void *device;
    uint32_t last_frame;
    unsigned command, position, last_symbol;
} transmit;
static struct {
    uint32_t last_frame;
    unsigned remaining, command;
    bool has_frame;
} receive;
static unsigned arrival;
static bool arrived, map_held;
static ULONGLONG map_sample;
static unsigned map_directions, map_edges;
static const void *map_device;
static SRWLOCK input_lock = SRWLOCK_INIT;

void bm_goodtrip_reset(void)
{
    AcquireSRWLockExclusive(&input_lock);
    memset(&transmit, 0, sizeof(transmit));
    memset(&receive, 0, sizeof(receive));
    arrived = map_held = false;
    map_sample = 0;
    map_directions = map_edges = 0;
    map_device = NULL;
    ReleaseSRWLockExclusive(&input_lock);
}

static void pack_symbol(FrameInput *frame, unsigned symbol)
{
    // Keep the two control bits that J511 reads. Its serializer carries the whole byte.
    frame->control = (uint8_t)((frame->control & NATIVE_CONTROL_BITS) | ((symbol & 63) << 2));
    frame->flags = (uint16_t)((frame->flags & ~SPARE_FLAG) | ((symbol & WIRE_START) ? SPARE_FLAG : 0));
}

static unsigned command_symbol(unsigned command, unsigned position)
{
    // One start symbol carries six bits. Two continuations carry five bits each.
    if (position == 0)
        return WIRE_START | (command >> 10);
    return WIRE_NEXT | ((command >> (position == 1 ? 5 : 0)) & (WIRE_NEXT - 1));
}

__attribute__((used, noinline))
static int __cdecl pack_frame(unsigned action, FrameInput *frame, void *device)
{
    if (action != MAP_ACTION || !device || !frame)
        return native_action_bit(action);
    const int role = friend_room_role();
    if (!role)
        return NO_WIRE_BIT;
    void **methods = *(void ***)device;
    bool (__thiscall *pressed)(void *, unsigned) = methods[DEVICE_PRESSED / sizeof(void *)];
    const bool held = pressed(device, MAP_ACTION);
    // Sample movement and firing from the local device holding the map.
    unsigned directions = 0;
    if (held && role == ROLE_HOST) {
        for (unsigned i = 0; i < 8; ++i)
            if (pressed(device, i))
                directions |= 1u << i;
    }
    const uint64_t now = GetTickCount64();
    AcquireSRWLockExclusive(&input_lock);
    if (!map_device || map_device == device || now - map_sample >= 500) {
        if (!held || device != map_device || now - map_sample >= 500)
            map_directions = map_edges = 0;
        map_edges |= directions & ~map_directions;
        map_directions = directions;
        map_held = held;
        map_device = map_held ? device : NULL;
        map_sample = now;
    }
    if (role != ROLE_HOST)
        goto done;
    if (transmit.device == device && frame->number == transmit.last_frame) {
        pack_symbol(frame, transmit.last_symbol);
        goto done;
    }
    if (!transmit.position)
        goto done;
    if (transmit.position > 1 && transmit.device != device) {
        const uint32_t elapsed = frame->number - transmit.last_frame;
        if (elapsed <= 1 || elapsed >= 0x80000000u)
            goto done;
        transmit.position = 1;
    }
    transmit.device = device;
    unsigned position = transmit.position - 1;
    if (position && frame->number != transmit.last_frame + 1)
        position = 0;
    transmit.last_symbol = command_symbol(transmit.command, position);
    pack_symbol(frame, transmit.last_symbol);
    transmit.last_frame = frame->number;
    transmit.position = position + 1 == WIRE_FRAMES ? 0 : position + 2;
done:
    ReleaseSRWLockExclusive(&input_lock);
    return NO_WIRE_BIT;
}

static void decode_frame(const FrameInput *frame)
{
    if (receive.has_frame && frame->number == receive.last_frame)
        return;
    if (frame->number != receive.last_frame + 1)
        receive.remaining = 0;
    receive.has_frame = true;
    receive.last_frame = frame->number;
    const unsigned symbol = ((frame->flags & SPARE_FLAG) ? WIRE_START : 0) | (frame->control >> 2);
    if (symbol & WIRE_START) {
        receive.command = symbol & (WIRE_START - 1);
        receive.remaining = WIRE_FRAMES - 1;
        return;
    }
    if (!(symbol & WIRE_NEXT)) {
        receive.remaining = 0;
        return;
    }
    if (!receive.remaining)
        return;

    receive.command = (receive.command << 5) | (symbol & (WIRE_NEXT - 1));
    if (!--receive.remaining && !__builtin_parity(receive.command)) {
        const unsigned command = receive.command >> 1;
        if ((command < ITEM_BASE && command / GRID_COUNT != command % GRID_COUNT) ||
            (command >= ITEM_BASE && command < ITEM_BASE + 2 * ITEM_MAX)) {
            arrival = command;
            arrived = true;
        }
    }
}

__attribute__((used, noinline))
static int __cdecl unpack_frame(unsigned action, const uint8_t *device, const FrameInput *frame)
{
    if (action != MAP_ACTION || !device || !frame)
        return native_action_bit(action);
    const uint64_t owner = friend_room_owner();
    if (owner && profile_steam_id(device + DEVICE_PROFILE) == owner) {
        AcquireSRWLockExclusive(&input_lock);
        decode_frame(frame);
        ReleaseSRWLockExclusive(&input_lock);
    }
    return NO_WIRE_BIT;
}

__attribute__((naked))
static int __fastcall pack_action(unsigned action __attribute__((unused)))
{
    __asm__ volatile("pushl 12(%ebp)\n\tpushl %edi\n\tpushl %ecx\n\t"
                     "call _pack_frame\n\taddl $12, %esp\n\tret");
}

__attribute__((naked))
static int __fastcall unpack_action(unsigned action __attribute__((unused)))
{
    __asm__ volatile("pushl -28(%ebp)\n\tpushl -52(%ebp)\n\tpushl %ecx\n\t"
                     "call _unpack_frame\n\taddl $12, %esp\n\tret");
}

static int __cdecl room_role_lua(Lua *state)
{
    lua_push_integer(state, friend_room_role());
    return 1;
}

static int __cdecl input_lua(Lua *state)
{
    AcquireSRWLockExclusive(&input_lock);
    const bool held = map_held && GetTickCount64() - map_sample < 500;
    const unsigned directions = map_directions, edges = map_edges;
    map_edges = 0;
    ReleaseSRWLockExclusive(&input_lock);
    lua_push_bool(state, held);
    if (!held)
        return 1;
    lua_push_integer(state, directions);
    lua_push_integer(state, edges);
    return 3;
}

static bool submit_command(unsigned command)
{
    if (friend_room_role() != ROLE_HOST)
        return false;
    AcquireSRWLockExclusive(&input_lock);
    const bool accepted = !transmit.position && !arrived;
    if (accepted) {
        transmit.command = (command << 1) | __builtin_parity(command);
        transmit.position = 1;
    }
    ReleaseSRWLockExclusive(&input_lock);
    return accepted;
}

static int take_command(bool item)
{
    AcquireSRWLockExclusive(&input_lock);
    int command = -1;
    if (arrived && (arrival >= ITEM_BASE) == item) {
        command = (int)arrival;
        arrived = false;
    }
    ReleaseSRWLockExclusive(&input_lock);
    return command;
}

static int __cdecl send_lua(Lua *state)
{
    int have_from, have_to;
    const int64_t from = lua_integer(state, 1, &have_from);
    const int64_t to = lua_integer(state, 2, &have_to);
    const bool accepted = have_from && have_to && from >= 0 && from < GRID_COUNT &&
                          to >= 0 && to < GRID_COUNT && from != to &&
                          submit_command((unsigned)from * GRID_COUNT + (unsigned)to);
    lua_push_bool(state, accepted);
    return 1;
}

static int __cdecl take_lua(Lua *state)
{
    const int command = take_command(false);
    if (command < 0)
        return 0;
    lua_push_integer(state, command / GRID_COUNT);
    lua_push_integer(state, command % GRID_COUNT);
    return 2;
}

static int __cdecl reset_lua(Lua *state)
{
    (void)state;
    bm_goodtrip_reset();
    return 0;
}

static int __cdecl has_goodtrip_plus_lua(Lua *state)
{
    lua_push_bool(state, goodtrip_plus_loaded);
    return 1;
}

static int __cdecl simulation_frame_lua(Lua *state)
{
    const uint8_t *net = *net_state;
    if (!net || !net[BM_NET_ACTIVE])
        return 0;
    uint32_t frame;
    memcpy(&frame, net + BM_NET_FRAME, sizeof(frame));
    lua_push_integer(state, frame);
    return 1;
}

static int __cdecl local_controller_lua(Lua *state)
{
    uint32_t controller;
    if (!bm_runtime_local_controller(&controller)) return 0;
    lua_push_integer(state, controller);
    return 1;
}

static int __cdecl send_item_lua(Lua *state)
{
    int valid = 0;
    const int64_t item = lua_integer(state, 1, &valid);
    const bool accepted = valid && item && item >= -ITEM_MAX && item <= ITEM_MAX &&
                          submit_command(ITEM_BASE + (item < 0 ? ITEM_MAX - (int)item : (int)item) - 1);
    lua_push_bool(state, accepted);
    return 1;
}

static int __cdecl take_item_lua(Lua *state)
{
    const int command = take_command(true);
    if (command < 0)
        return 0;
    const int item = command - ITEM_BASE + 1;
    lua_push_integer(state, item > ITEM_MAX ? ITEM_MAX - item : item);
    return 1;
}

static const char *current_script(size_t *size)
{
    uint32_t length, capacity;
    memcpy(&length, script_path + 16, sizeof(length));
    memcpy(&capacity, script_path + 20, sizeof(capacity));
    if (length > 32767 || capacity < length)
        return NULL;
    const char *path = (const char *)script_path;
    if (capacity >= 16)
        memcpy(&path, script_path, sizeof(path));
    *size = length;
    return path;
}

static bool separator(char value)
{
    return value == '/' || value == '\\';
}

static bool script_ends_with(const char *path, size_t length, const char *suffix)
{
    const size_t count = strlen(suffix);
    if (!path || length < count || (length > count && !separator(path[length - count - 1])))
        return false;
    path += length - count;
    for (size_t i = 0; i < count; ++i) {
        char c = path[i];
        if (separator(c))
            c = '/';
        if (c >= 'A' && c <= 'Z')
            c += 'a' - 'A';
        if (c != suffix[i])
            return false;
    }
    return true;
}

static bool folder_contains_ci(const char *name, size_t length, const char *needle)
{
    const size_t nlen = strlen(needle);
    if (!nlen || length < nlen)
        return false;
    for (size_t i = 0; i + nlen <= length; ++i) {
        if (_strnicmp(name + i, needle, nlen) == 0)
            return true;
    }
    return false;
}

static bool is_goodtrip_plus_folder(const char *name, size_t length)
{
    if (folder_contains_ci(name, length, "3813175350"))
        return true;
    for (size_t i = 0; i + 12 <= length; ++i) {
        if (_strnicmp(name + i, "good", 4) != 0)
            continue;
        size_t next = i + 4;
        while (next < length && (name[next] == ' ' || name[next] == '_' || name[next] == '-'))
            ++next;
        if (next + 4 > length || _strnicmp(name + next, "trip", 4) != 0)
            continue;
        next += 4;
        while (next < length && (name[next] == ' ' || name[next] == '_' || name[next] == '-'))
            ++next;
        if (next + 4 <= length && _strnicmp(name + next, "plus", 4) == 0)
            return true;
    }
    return false;
}

static bool is_desync_guard_folder(const char *name, size_t length)
{
    return folder_contains_ci(name, length, "3760197742") ||
           folder_contains_ci(name, length, "desyncguard") ||
           folder_contains_ci(name, length, "desync_guard");
}

static bool is_timemachine_fixed_folder(const char *name, size_t length)
{
    if (folder_contains_ci(name, length, "3169946719"))
        return true;
    return folder_contains_ci(name, length, "timemachine") &&
           folder_contains_ci(name, length, "fixed");
}

static bool goodtrip_name(const char *name, size_t length)
{
    if (is_goodtrip_plus_folder(name, length))
        return false;
    for (size_t i = 0; i + 8 <= length; ++i) {
        if (_strnicmp(name + i, "good", 4) != 0)
            continue;
        size_t next = i + 4;
        while (next < length && (name[next] == ' ' || name[next] == '_' || name[next] == '-'))
            ++next;
        if (next + 4 <= length && _strnicmp(name + next, "trip", 4) == 0)
            return true;
    }
    return false;
}

static bool catalog_blocks(const char *name, size_t length)
{
    WCHAR path[1024];
    const WCHAR filename[] = L"\\blocked-mods.txt";
    const DWORD size = GetEnvironmentVariableW(L"BETTERMULTIPLAYER_MODSYNC", path, ARRAYSIZE(path));
    if (!size || size >= ARRAYSIZE(path) || size + ARRAYSIZE(filename) > ARRAYSIZE(path))
        return false;
    memcpy(path + size, filename, sizeof(filename));
    FILE *catalog = _wfopen(path, L"rb");
    if (!catalog)
        return false;

    WCHAR folder[MAX_PATH], ansi_folder[MAX_PATH];
    const int utf8_count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, name, (int)length, folder, ARRAYSIZE(folder));
    const int ansi_count = MultiByteToWideChar(CP_ACP, 0, name, (int)length, ansi_folder, ARRAYSIZE(ansi_folder));
    bool blocked = false;
    char line[1024];
    while (!blocked && fgets(line, sizeof(line), catalog)) {
        WCHAR entry[MAX_PATH];
        const int entry_count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, line,
                                                    (int)strcspn(line, "\r\n"), entry, ARRAYSIZE(entry));
        blocked = entry_count &&
                  ((utf8_count && CompareStringOrdinal(folder, utf8_count, entry, entry_count, TRUE) == CSTR_EQUAL) ||
                   (ansi_count && CompareStringOrdinal(ansi_folder, ansi_count, entry, entry_count, TRUE) == CSTR_EQUAL));
    }
    fclose(catalog);
    return blocked;
}

static bool extract_mod_folder(const char *path, size_t length, const char **folder, size_t *folder_length)
{
    if (!script_ends_with(path, length, "main.lua") || length < sizeof("mods/a/main.lua") - 1)
        return false;
    const size_t end = length - (sizeof("/main.lua") - 1);
    size_t start = end;
    while (start && !separator(path[start - 1]))
        --start;
    if (start == 0 || !script_ends_with(path, start - 1, "mods"))
        return false;
    *folder = path + start;
    *folder_length = end - start;
    return true;
}

static bool blocked_mod_script(const char *path, size_t length, bool *is_desync_guard)
{
    const char *folder = NULL;
    size_t folder_length = 0;
    if (!extract_mod_folder(path, length, &folder, &folder_length))
        return false;
    static const char rgon_notice[] = "repentogon_3127536138";
    if (folder_length == sizeof(rgon_notice) - 1 && !_strnicmp(folder, rgon_notice, folder_length))
        return true;
    if (is_desync_guard_folder(folder, folder_length)) {
        if (is_desync_guard) *is_desync_guard = true;
        return true;
    }
    return catalog_blocks(folder, folder_length) || goodtrip_name(folder, folder_length);
}

static void __cdecl safe_lua_unref(Lua *state, int table, int ref)
{
    if (!state || state != live_lua_state || ref <= 0 || !stock_lua_unref)
        return;
    stock_lua_unref(state, table, ref);
}

static void __cdecl close_lua(Lua *state)
{
    if (state == live_lua_state) {
        live_lua_state = NULL;
        initialized = rng_initialized = desync_guard_initialized = goodtrip_plus_loaded = minimap_ready = false;
        bm_goodtrip_reset();
    }
    stock_lua_close(state);
}

static void install_lua_unref_guard(HMODULE lua)
{
    if (stock_lua_unref)
        return;
    void (__cdecl *native_unref)(Lua *, int, int) = (void (__cdecl *)(Lua *, int, int))(void *)GetProcAddress(lua, "luaL_unref");
    if (!native_unref)
        return;
    uint8_t *image = (uint8_t *)GetModuleHandleW(NULL);
    void **slot = (void **)(image + LUA_UNREF_IMPORT);
    void **close_slot = (void **)(image + LUA_CLOSE_IMPORT);
    void *native_close = (void *)GetProcAddress(lua, "lua_close");
    if (*slot != (void *)native_unref || !native_close || *close_slot != native_close)
        return;
    DWORD previous, discarded;
    const size_t span = LUA_CLOSE_IMPORT - LUA_UNREF_IMPORT + sizeof(*slot);
    if (!VirtualProtect(slot, span, PAGE_READWRITE, &previous))
        return;
    stock_lua_unref = native_unref;
    stock_lua_close = native_close;
    *close_slot = (void *)close_lua;
    *slot = (void *)safe_lua_unref;
    VirtualProtect(slot, span, previous, &discarded);
}

static bool load_lua_api(void);

typedef struct {
    const char *before, *after;
} ScriptEdit;

static bool prepare_script(Lua *state, const char *path, size_t path_length,
                           const ScriptEdit *edits, size_t edit_count, size_t required)
{
    if (!path || !path_length || path_length > 32767 || lua_top(state) < 1)
        return false;
    WCHAR *wide = malloc((path_length + 1) * sizeof(*wide));
    if (!wide)
        return false;
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, (int)path_length, wide, (int)path_length);
    wide[count] = 0;
    FILE *file = count ? _wfopen(wide, L"rb") : NULL;
    free(wide);
    if (!file)
        file = fopen(path, "rb");
    if (!file)
        return false;
    const bool seeked = fseek(file, 0, SEEK_END) == 0;
    const long size = seeked ? ftell(file) : -1;
    if (size <= 0 || size > 128 * 1024 || fseek(file, 0, SEEK_SET) != 0) {
        fclose(file);
        return false;
    }

    size_t capacity = (size_t)size + 1;
    for (size_t i = 0; i < edit_count; ++i)
        capacity += strlen(edits[i].after);
    char *source = malloc(capacity);
    char *chunk = malloc(path_length + 2);
    bool complete = source && chunk && fread(source, 1, (size_t)size, file) == (size_t)size;
    fclose(file);
    if (complete) {
        size_t cur_size = (size_t)size;
        source[cur_size] = '\0';
        for (size_t i = 0; i < edit_count; ++i) {
            const char *before = edits[i].before, *after = edits[i].after;
            const size_t old_length = strlen(before), new_length = strlen(after);
            char *draw = strstr(source, before);
            if (!draw && i >= required)
                continue;
            if (!draw || strstr(draw + old_length, before)) {
                complete = false;
                break;
            }
            memmove(draw + new_length, draw + old_length, cur_size - (size_t)(draw - source) - old_length + 1);
            memcpy(draw, after, new_length);
            cur_size = cur_size - old_length + new_length;
        }
        if (complete) {
            chunk[0] = '@';
            memcpy(chunk + 1, path, path_length);
            chunk[path_length + 1] = 0;
            const size_t skip_bom = cur_size >= 3 && memcmp(source, "\xef\xbb\xbf", 3) == 0 ? 3 : 0;
            const int top = lua_top(state);
            complete = lua_load(state, source + skip_bom, cur_size - skip_bom, chunk, "t") == 0;
            if (complete)
                lua_copy(state, -1, top);
            lua_reset_top(state, top);
        }
    }
    free(chunk);
    free(source);
    return complete;
}

static bool prepare_planetarium(Lua *state, const char *path, size_t length)
{
    // Planetarium Chance 11.1 probes achievements by spawning a slot during HUD layout.
    static const ScriptEdit edits[] = {
        { "local function CanRunUnlockAchievements()",
          "local function CanRunUnlockAchievements() "
          "if BetterMultiplayerRng.InSession() then "
          "return Isaac.GetChallenge() == 0 and not Game():GetSeeds():IsCustomRun() end" }
    };
    return prepare_script(state, path, length, edits, ARRAYSIZE(edits), 1);
}

static bool prepare_timemachine(Lua *state, const char *path, size_t length, bool fixed)
{
    // Extra ticks may remove the machine or replace a player during a callback.
    static const ScriptEdit legacy[] = {
        { "math.floor(tmmc.speed[i]-0.5+math.random())",
          "math.floor(tmmc.speed[i]-0.5+BetterMultiplayerRng.TimeMachine(slot.InitSeed, pl.InitSeed))" },
        { "tmmc.player = {Isaac.GetPlayer(0)}", "tmmc.player = {}" },
        { "local pl = tmmc.player[i]", "if i > Game():GetNumPlayers() then break end "
          "local pl = Isaac.GetPlayer(i-1)" },
        { "if pl.Position:Distance(slot.Position)", "if pl and pl:Exists() and not pl:IsDead() "
          "and slot:Exists() and pl.Position:Distance(slot.Position)" },
        { "slot:Update()", "if not slot:Exists() then break end slot:Update() "
          "if not slot:Exists() or not pl:Exists() or pl:IsDead() then break end" },
        { "\n            pl:Update()", "\n            pl:Update() "
          "if not pl:Exists() or pl:IsDead() then break end" }
    };
    static const ScriptEdit fixed_edits[] = {
        { "if shifted_pads and slot < 16 then",
          "if shifted_pads and slot < 16 and not BetterMultiplayerRng.Online() then" },
        { "elseif tmmc.enableModded and can_pump then",
          "elseif tmmc.enableModded and can_pump and not BetterMultiplayerRng.Online() then" },
        { "local ent = target.ent", "local ent = target.ent "
          "if not player or not player:Exists() or player:IsDead() or not ent:Exists() then break end" },
        { "slot:Update()", "if not slot:Exists() then break end slot:Update() "
          "if not slot:Exists() or not player:Exists() or player:IsDead() then break end" },
        { "local oldPosition = player.Position", "if not slot:Exists() or not player:Exists() or player:IsDead() "
          "then break end local oldPosition = player.Position" },
        { "\n        player:Update()", "\n        player:Update() "
          "if not player:Exists() or player:IsDead() or not slot:Exists() then break end" },
        { "\n            player:Update()", "\n            player:Update() "
          "if not player:Exists() or player:IsDead() or not slot:Exists() then break end" },
        { "chest:Update()", "if not chest:Exists() then break end chest:Update()" }
    };
    return fixed ? prepare_script(state, path, length, fixed_edits, ARRAYSIZE(fixed_edits), 0)
                 : prepare_script(state, path, length, legacy, ARRAYSIZE(legacy), 1);
}

static void prepare_goodtrip_plus(Lua *state, const char *main_path, size_t main_length)
{
    static const char before[] = "player:SetShootingCooldown(2)";
    static const char after[] =
        "if gt._bmMapRole and gt._bmMapRole() == 0 then player:SetShootingCooldown(2) end";
    static const char prefix[] = "local Input = setmetatable({}, {__index=Input})\n";
    static const char marker[] = "\ngt._bmLocalInput = Input\ngt._bmMapPatched = true\n";
    if (!main_path || main_length < 8 || !script_ends_with(main_path, main_length, "main.lua") ||
        !lua_getglobal || !lua_getfield || !lua_setfield || !lua_check_stack(state, 4))
        return;

    const size_t dir_len = main_length - 8;
    const char suffix[] = "scripts/gtp.lua";
    const size_t gtp_len = dir_len + sizeof(suffix) - 1;
    if (gtp_len > 32767)
        return;

    char *gtp_path = malloc(gtp_len + 1);
    if (!gtp_path)
        return;
    memcpy(gtp_path, main_path, dir_len);
    memcpy(gtp_path + dir_len, suffix, sizeof(suffix));

    WCHAR *wide = malloc((gtp_len + 1) * sizeof(*wide));
    FILE *file = NULL;
    if (wide) {
        int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, gtp_path, (int)gtp_len, wide, (int)gtp_len);
        wide[count] = 0;
        if (count)
            file = _wfopen(wide, L"rb");
        free(wide);
    }
    if (!file)
        file = fopen(gtp_path, "rb");
    if (!file) {
        free(gtp_path);
        return;
    }
    const bool seeked = fseek(file, 0, SEEK_END) == 0;
    const long size = seeked ? ftell(file) : -1;
    if (size <= 0 || size > 512 * 1024 || fseek(file, 0, SEEK_SET) != 0) {
        fclose(file);
        free(gtp_path);
        return;
    }

    char *source = malloc((size_t)size + sizeof(prefix) + sizeof(after) + sizeof(marker));
    char *chunk = malloc(gtp_len + 2);
    const bool read_ok = source && chunk && fread(source, 1, (size_t)size, file) == (size_t)size;
    fclose(file);
    if (read_ok) {
        size_t cur_size = (size_t)size;
        source[cur_size] = '\0';
        char *hit = strstr(source, before);
        if (hit && strstr(source, "SetShootingCooldown") == hit + sizeof("player:") - 1 &&
            !strstr(hit + sizeof(before) - 1, "SetShootingCooldown")) {
            const size_t old_len = sizeof(before) - 1;
            const size_t new_len = sizeof(after) - 1;
            memmove(hit + new_len, hit + old_len, cur_size - (size_t)(hit - source) - old_len + 1);
            memcpy(hit, after, new_len);
            cur_size = cur_size - old_len + new_len;
            memcpy(source + cur_size, marker, sizeof(marker));
            cur_size += sizeof(marker) - 1;
            chunk[0] = '@';
            memcpy(chunk + 1, gtp_path, gtp_len + 1);
            const size_t skip_bom = cur_size >= 3 && memcmp(source, "\xef\xbb\xbf", 3) == 0 ? 3 : 0;
            cur_size -= skip_bom;
            memmove(source + sizeof(prefix) - 1, source + skip_bom, cur_size);
            memcpy(source, prefix, sizeof(prefix) - 1);
            cur_size += sizeof(prefix) - 1;
            const int top = lua_top(state);
            if (lua_getglobal(state, "package") == 5 &&
                lua_getfield(state, -1, "preload") == 5 &&
                lua_load(state, source, cur_size, chunk, "t") == 0) {
                lua_setfield(state, -2, "scripts.gtp");
            }
            lua_reset_top(state, top);
        }
    }
    free(chunk);
    free(source);
    free(gtp_path);
}

static bool prepare_range_fix(Lua *state, const char *path, size_t length)
{
    // Range Fix 1.1 looks up a swing's parent by spawner. Require two live references.
    static const ScriptEdit edits[] = {
        { "if (GetPtrHash(ent.SpawnerEntity) == GetPtrHash(knife.SpawnerEntity)) then",
          "local a,b=ent.SpawnerEntity,knife.SpawnerEntity; "
          "if a and b and a:Exists() and b:Exists() and GetPtrHash(a)==GetPtrHash(b) then" },
        { "local scale = targetPosition.X * multiplier + 1;",
          "local scale = targetPosition.X * multiplier + 1; "
          "if scale ~= scale or scale <= 0 or scale == math.huge then return end; "
          "scale = math.min(scale, 8);" }
    };
    return prepare_script(state, path, length, edits, ARRAYSIZE(edits), 0);
}

static bool run_companion(Lua *state, const char *name, const char *code, size_t length,
                          const LuaFunction *inputs, unsigned count)
{
    if (!lua_check_stack(state, (int)count + 2))
        return false;
    const int top = lua_top(state);
    int status = lua_load(state, code, length, name, "t");
    if (!status) {
        for (unsigned i = 0; i < count; ++i)
            lua_push_function(state, inputs[i], 0);
        status = (*stock_pcall)(state, (int)count, 0, 0, 0, NULL);
    }
    if (status) {
        const char *error = lua_string(state, -1, NULL);
        if (error) report(error);
    }
    lua_reset_top(state, top);
    return status == 0;
}

static int __cdecl run_script(Lua *state, int args, int results, int err, intptr_t context, LuaContinuation next)
{
    size_t length = 0;
    const char *path = current_script(&length);
    const bool startup = script_ends_with(path, length, "resources/scripts/main.lua");
    if (startup) {
        live_lua_state = state;
        bm_goodtrip_reset();
    }
    bool skipped_desync_guard = false;
    if (args == 0 && results == -1 && blocked_mod_script(path, length, &skipped_desync_guard) && lua_reset_top) {
        lua_reset_top(state, -2);
        report(skipped_desync_guard
                   ? "Skipped standalone IsaacOnlineDesyncGuard (built-in DesyncGuard active).\r\n"
                   : "Skipped a superseded mod from the session catalog.\r\n");
        return 0;
    }
    const char *mod_folder = NULL;
    size_t mod_folder_length = 0;
    const bool is_mod_main = args == 0 && results == -1 && extract_mod_folder(path, length, &mod_folder, &mod_folder_length);
    const bool timemachine_legacy = is_mod_main && (script_ends_with(path, length, "timemachine_2617557401/main.lua") ||
        (mod_folder_length >= 11 && memcmp(mod_folder + mod_folder_length - 11, "_2617557401", 11) == 0));
    const bool timemachine_fixed = is_mod_main && !timemachine_legacy && is_timemachine_fixed_folder(mod_folder, mod_folder_length);
    const bool goodtrip_plus = is_mod_main && is_goodtrip_plus_folder(mod_folder, mod_folder_length);
    const bool planetarium = is_mod_main &&
        (script_ends_with(path, length, "planetarium chance/main.lua") ||
         (mod_folder_length >= 11 && memcmp(mod_folder + mod_folder_length - 11, "_2489006943", 11) == 0));
    if (planetarium) {
        bool ready = rng_initialized && lua_check_stack(state, 2) && prepare_planetarium(state, path, length);
        report(ready ? "Planetarium Chance HUD guard ready.\r\n" :
                       "Planetarium Chance HUD probe signature mismatch.\r\n");
    }
    const bool range_fix = is_mod_main &&
        (script_ends_with(path, length, "range_fix_for_bones_and_sword/main.lua") ||
         (mod_folder_length >= 11 && memcmp(mod_folder + mod_folder_length - 11, "_3033566163", 11) == 0));
    if (range_fix && (!desync_guard_initialized || !lua_check_stack(state, 2) ||
                      !prepare_range_fix(state, path, length))) {
        mod_scripts_failed = true;
        report("Range Fix script preparation failed.\r\n");
    }
    if (goodtrip_plus && rng_initialized)
        prepare_goodtrip_plus(state, path, length);
    if (timemachine_legacy || timemachine_fixed)
        timemachine_ready = timemachine_ready && rng_initialized && lua_check_stack(state, 2) &&
                            prepare_timemachine(state, path, length, timemachine_fixed);

    // Nested includes can replace the game's current script string during pcall.
    char script_name[1024];
    if (is_mod_main) {
        size_t shown = length < sizeof(script_name) ? length : sizeof(script_name) - 1;
        memcpy(script_name, path, shown);
        script_name[shown] = 0;
    }
    const int result = (*stock_pcall)(state, args, results, err, context, next);
    if (timemachine_legacy) {
        timemachine_ready &= result == 0;
        report(timemachine_ready ? "TimeMachine shared RNG ready.\r\n" :
                                   "TimeMachine shared RNG could not be installed.\r\n");
    } else if (timemachine_fixed) {
        timemachine_ready &= result == 0;
        report(timemachine_ready ? "TimeMachine [Fixed] shared RNG ready.\r\n" :
                                   "TimeMachine [Fixed] shared RNG could not be installed.\r\n");
    }
    if (is_mod_main && result == 0 && !minimap_ready && initialized && lua_check_stack(state, 4)) {
        const int top = lua_top(state);
        minimap_ready = lua_getglobal(state, "MinimapAPI") == 5 &&
                        lua_getfield(state, -1, "GetConfig") == 6 &&
                        lua_getfield(state, -2, "IsLarge") == 6 &&
                        lua_getfield(state, -3, "GetLevel") == 6;
        lua_reset_top(state, top);
        if (minimap_ready)
            report("MiniMAPI Lua interface ready.\r\n");
    }
    if (goodtrip_plus && result == 0) {
        goodtrip_plus_loaded = true;
        report("GoodTripPlus main script loaded.\r\n");
    }
    if (!startup) {
        if (is_mod_main && result != 0) {
            mod_scripts_failed = true;
            report("Mod script failed during startup.");
            report(script_name);
        }
        return result;
    }
    initialized = rng_initialized = desync_guard_initialized = goodtrip_plus_loaded = minimap_ready = false;
    mod_scripts_failed = false;
    timemachine_ready = true;
    if (result || !load_lua_api()) {
        report("Could not initialize the Better Multiplayer Lua support.\r\n");
        return result;
    }

    const LuaFunction random_inputs[] = {simulation_frame_lua, room_role_lua, local_controller_lua};
    rng_initialized = run_companion(state, "BetterMultiplayer/SharedRng", shared_rng, sizeof(shared_rng),
                                    random_inputs, ARRAYSIZE(random_inputs));
    const LuaFunction guard_inputs[] = {room_role_lua, simulation_frame_lua, send_item_lua, take_item_lua};
    desync_guard_initialized = run_companion(state, "BetterMultiplayer/DesyncGuard", desync_guard, sizeof(desync_guard),
                                             guard_inputs, ARRAYSIZE(guard_inputs));
    report(desync_guard_initialized ? "Built-in DesyncGuard ready.\r\n" : "Could not initialize built-in DesyncGuard.\r\n");
    extract_goodtrip_assets();
    const LuaFunction goodtrip_inputs[] = {room_role_lua, input_lua, send_lua, take_lua, reset_lua, has_goodtrip_plus_lua};
    initialized = run_companion(state, "BetterMultiplayer/GoodTrip", companion, sizeof(companion),
                                goodtrip_inputs, ARRAYSIZE(goodtrip_inputs));
    report(initialized ? "Built-in GoodTrip ready.\r\n" : "Could not initialize built-in GoodTrip.\r\n");
    return result;
}

static bool calls_action(const uint8_t *image, unsigned site)
{
    int32_t distance;
    memcpy(&distance, image + site + 1, sizeof(distance));
    return image[site] == 0xe8 && distance == (int32_t)(NATIVE_ACTION - site - 5);
}

static bool load_lua_api(void)
{
    HMODULE lua = GetModuleHandleW(L"Lua5.3.3r.dll");
    if (!lua)
        return false;
    #define BIND(target, name) target = (__typeof__(target))(void *)GetProcAddress(lua, name); if (!target) return false
    BIND(lua_load, "luaL_loadbufferx");
    BIND(lua_top, "lua_gettop");
    BIND(lua_reset_top, "lua_settop");
    BIND(lua_copy, "lua_copy");
    BIND(lua_push_function, "lua_pushcclosure");
    BIND(lua_push_integer, "lua_pushinteger");
    BIND(lua_push_bool, "lua_pushboolean");
    BIND(lua_integer, "lua_tointegerx");
    BIND(lua_string, "lua_tolstring");
    BIND(lua_check_stack, "lua_checkstack");
    BIND(lua_getglobal, "lua_getglobal");
    BIND(lua_getfield, "lua_getfield");
    BIND(lua_setfield, "lua_setfield");
    #undef BIND
    install_lua_unref_guard(lua);
    return true;
}

bool bm_goodtrip_install(int (*room_role)(void), uint64_t (*room_owner)(void), void (*reporter)(const char *))
{
    if (installed)
        return true;
    uint8_t *image = (uint8_t *)GetModuleHandleW(NULL);
    const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)image;
    const IMAGE_NT_HEADERS32 *pe = (const IMAGE_NT_HEADERS32 *)(image + dos->e_lfanew);
    if (pe->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR32_MAGIC ||
        pe->OptionalHeader.SizeOfImage < BM_APP_OBJECT + sizeof(void *) ||
        !calls_action(image, PACK_ACTION) || !calls_action(image, UNPACK_ACTION) ||
        memcmp(image + BM_GAME_RVA(0x50ea35, 0x50ef25, 0x515425, 0x5155f5), "\x0f\xb6\x46\x0f", 4) || // Serialize the whole control byte.
        memcmp(image + BM_GAME_RVA(0x50eb55, 0x50f045, 0x515545, 0x515715), "\x88\x47\x0f", 3) ||     // Deserialize the whole control byte.
        memcmp(image + BM_GAME_RVA(0x523622, 0x523b32, 0x52a112, 0x52a302), "\xf6\x41\x0f\x02", 4) || // Read native control bit 1.
        memcmp(image + BM_GAME_RVA(0x523688, 0x523b98, 0x52a178, 0x52a368), "\x0f\xbe\x41\x0f", 4) ||
        memcmp(image + BM_GAME_RVA(0x523694, 0x523ba4, 0x52a184, 0x52a374), "\x83\xe0\x01", 3))      // Read native control bit 0.
        return false;

    uint8_t *pcall = image + SCRIPT_CALL;
    uintptr_t import;
    memcpy(&import, pcall + 2, sizeof(import));
    if (pcall[0] != 0xff || pcall[1] != 0x15 || import != (uintptr_t)(image + LUA_PCALL_IMPORT))
        return false;

    uint8_t *sites[] = { image + PACK_ACTION, image + UNPACK_ACTION, pcall };
    const uintptr_t targets[] = { (uintptr_t)pack_action, (uintptr_t)unpack_action, (uintptr_t)run_script };
    DWORD access[3], discarded;
    unsigned count = 0;
    while (count < 3 && VirtualProtect(sites[count], 6, PAGE_EXECUTE_READWRITE, &access[count]))
        ++count;
    if (count == 3) {
        native_action_bit = (int (__fastcall *)(unsigned))(image + NATIVE_ACTION);
        profile_steam_id = (uint64_t (__thiscall *)(const void *))(image + PROFILE_STEAM_ID);
        friend_room_role = room_role;
        friend_room_owner = room_owner;
        script_path = image + SCRIPT_PATH;
        net_state = (const uint8_t *const *)(image + BM_APP_OBJECT);
        stock_pcall = (void *)(image + LUA_PCALL_IMPORT);
        report = reporter;
        for (unsigned i = 0; i < count; ++i) {
            uint32_t offset = (uint32_t)(targets[i] - ((uintptr_t)sites[i] + 5));
            sites[i][0] = 0xe8;
            memcpy(sites[i] + 1, &offset, sizeof(offset));
        }
        pcall[5] = 0x90;
        for (unsigned i = 0; i < count; ++i)
            FlushInstructionCache(GetCurrentProcess(), sites[i], 6);
        installed = true;
    }
    while (count > 0) {
        --count;
        VirtualProtect(sites[count], 6, access[count], &discarded);
    }
    return installed;
}

bool bm_minimap_ready(void)
{
    return minimap_ready;
}

bool bm_mod_scripts_ready(void)
{
    return !mod_scripts_failed;
}

bool bm_goodtrip_ready(void)
{
    return initialized && desync_guard_initialized;
}

bool bm_shared_rng_ready(void)
{
    return rng_initialized && timemachine_ready;
}
