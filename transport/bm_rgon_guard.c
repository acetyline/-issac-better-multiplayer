#include <windows.h>
#include <string.h>
#include "bm_rgon_guard.h"

// REPENTOGON 1.1.3a ships Lua 5.4 under the original DLL name.
typedef struct lua_State RgonLua;
typedef int (__cdecl *LuaCallback)(RgonLua *);
typedef int (__cdecl *Continuation)(RgonLua *, int, intptr_t);
static struct {
    int (__cdecl *gettop)(RgonLua *);
    void (__cdecl *settop)(RgonLua *, int);
    int (__cdecl *getglobal)(RgonLua *, const char *);
    int (__cdecl *getfield)(RgonLua *, int, const char *);
    int (__cdecl *ref)(RgonLua *, int);
    void (__cdecl *unref)(RgonLua *, int, int);
    int (__cdecl *rawgeti)(RgonLua *, int, int64_t);
    int (__cdecl *load)(RgonLua *, const char *, size_t, const char *, const char *);
    void (__cdecl *pushfn)(RgonLua *, LuaCallback, int);
    void (__cdecl *pushint)(RgonLua *, int64_t);
    int (__cdecl *pcall)(RgonLua *, int, int, int, intptr_t, Continuation);
    const char *(__cdecl *string)(RgonLua *, int, size_t *);
} api;

static const char script[] = {
#embed "repentogon_guard.lua" suffix(,)
    '\n',
#embed "challenge45_guard.lua" suffix(,)
    '\n',
#embed "reverie_guard.lua"
};
enum {
    REGISTRY = -1001000, LUA_STATE = 0x18, J273_GAME = 0x7e49f4,
    GAME_FRAME = 0x25a70, GAME_SEED = 0x1bb88, GAME_CONSOLE = 0x67fd4,
    GAME_DEBUG = 0x25abc, SIMULATION_FLAGS = 0x38c,
    IMGUI_SHOW = 0x9e570, IMGUI_HIDE = 0x9d920, MENU_SHOWN = 0x62c36a
};

static void (*guard_log)(const char *);
static uint8_t *guard_image, *menu_shown;
static volatile LONG session, serial;
static bool lua_ready;
static unsigned render_id, drawing;
static void *next_script, *next_command, *next_update, *next_render;

static uint8_t *current_game(void)
{
    return *(uint8_t **)(guard_image + J273_GAME);
}

static int __cdecl lua_context(RgonLua *state)
{
    LONG id = InterlockedCompareExchange(&session, 0, 0);
    if (!id) return 0;
    const uint8_t *current = current_game();
    api.pushint(state, id);
    api.pushint(state, drawing);
    api.pushint(state, current ? *(const uint32_t *)(current + GAME_SEED) : 0);
    api.pushint(state, current ? *(const uint32_t *)(current + GAME_FRAME) : 0);
    return 4;
}

// Capture the same private getinfo function main_ex uses before it clears debug.
static bool __thiscall run_bundled(void *engine, const char *path)
{
    bool (__thiscall *original)(void *, const char *) = next_script;
    if (!path || strcmp(path, "resources/scripts/main_ex.lua"))
        return original(engine, path);

    lua_ready = false;
    RgonLua *state = *(RgonLua **)((uint8_t *)engine + LUA_STATE);
    if (!state) return original(engine, path);
    int top = api.gettop(state), info = -1;
    if (api.getglobal(state, "debug") == 5 && api.getfield(state, -1, "getinfo") == 6)
        info = api.ref(state, REGISTRY);
    api.settop(state, top);
    bool result = original(engine, path);

    // LuaInit caches both callback dispatchers as soon as this hook returns.
    top = api.gettop(state);
    int error = api.load(state, script, sizeof(script), "@BetterMultiplayer/repentogon_guard.lua", "t");
    if (!error) {
        api.pushfn(state, lua_context, 0);
        api.rawgeti(state, REGISTRY, info);
        error = api.pcall(state, 2, 0, 0, 0, NULL);
    }
    if (info >= 0) api.unref(state, REGISTRY, info);
    if (error) {
        const char *reason = api.string(state, -1, NULL);
        guard_log(reason ? reason : "REPENTOGON Lua guard initialization failed.");
    } else {
        lua_ready = true;
        guard_log("REPENTOGON RNG and ImGui guards ready.");
    }
    api.settop(state, top);
    return result;
}

// MSVC x86 std::string with the small-string buffer inline.
typedef struct {
    union { const char *heap; char small[16]; };
    uint32_t length, capacity;
} CommandString;

static bool matches(const CommandString *command, const char *literal)
{
    if (!command || command->length != strlen(literal) || command->capacity < command->length)
        return false;
    const char *text = command->capacity < 16 ? command->small : command->heap;
    return text && !memcmp(text, literal, command->length);
}

static void __thiscall run_command(void *console, CommandString *input, void *output, void *player)
{
    if (session && !matches(input, "help") && !matches(input, "reloadshaders"))
        return;
    ((void (__thiscall *)(void *, CommandString *, void *, void *))next_command)(console, input, output, player);
}

static void close_overlay(void)
{
    if (!session || !menu_shown || !*menu_shown) return;
    *menu_shown = 0;
    uint8_t *current = current_game();
    if (current && *(int *)(current + GAME_CONSOLE) == 2)
        *(int *)(current + GAME_CONSOLE) = 0;
}

static void __stdcall manager_update(bool arg)
{
    close_overlay();
    if (session) {
        uint8_t *current = current_game();
        if (current) *(uint32_t *)(current + GAME_DEBUG) &= ~SIMULATION_FLAGS;
    }
    ((void (__stdcall *)(bool))next_update)(arg);
    close_overlay();
}

static void __thiscall manager_render(void *manager)
{
    close_overlay();
    unsigned previous = drawing;
    if (++render_id == 0) ++render_id;
    drawing = render_id;
    ((void (__thiscall *)(void *))next_render)(manager);
    drawing = previous;
    close_overlay();
}

static bool module_size(const uint8_t *base, unsigned required)
{
    if (!base) return false;
    const IMAGE_DOS_HEADER *dos = (const void *)base;
    const IMAGE_NT_HEADERS32 *nt = (const void *)(base + dos->e_lfanew);
    return nt->OptionalHeader.SizeOfImage >= required;
}

typedef void (__cdecl *ZhlAdd)(const char *, const void *, void *, void **, int);

// Use the loader's hook chain and the matching MSVC type descriptors from libzhl.
static bool register_hooks(uint8_t *zhl, ZhlAdd add)
{
    static const struct {
        const char *name, *type;
        unsigned rva;
        void *handler, **original;
    } hooks[] = {
        { "LuaEngine::RunBundledScript", ".P8LuaEngine@@AE_NPBD@Z", 0x166688, run_bundled, &next_script },
        { "Console::RunCommand", ".P8Console@@AEXAAV?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@PAV12@PAUEntity_Player@@@Z", 0x165c68, run_command, &next_command },
        { "Manager::Update", ".P6AX_N@Z", 0x160914, manager_update, &next_update },
        { "Manager::Render", ".P8Manager@@AEXXZ", 0x160a7c, manager_render, &next_render }
    };
    if (!add || !module_size(zhl, 0x166700)) return false;
    for (unsigned i = 0; i < ARRAYSIZE(hooks); ++i)
        if (memcmp(zhl + hooks[i].rva + 8, hooks[i].type, strlen(hooks[i].type) + 1))
            return false;
    for (unsigned i = 0; i < ARRAYSIZE(hooks); ++i)
        add(hooks[i].name, zhl + hooks[i].rva, hooks[i].handler, hooks[i].original, -20000);
    return true;
}

static bool bind_lua(HMODULE lua)
{
    if (!lua) return false;
#define BIND(field, symbol) if (!(api.field = (void *)GetProcAddress(lua, symbol))) return false
    BIND(gettop, "lua_gettop");
    BIND(settop, "lua_settop");
    BIND(getglobal, "lua_getglobal");
    BIND(getfield, "lua_getfield");
    BIND(ref, "luaL_ref");
    BIND(unref, "luaL_unref");
    BIND(rawgeti, "lua_rawgeti");
    BIND(load, "luaL_loadbufferx");
    BIND(pushfn, "lua_pushcclosure");
    BIND(pushint, "lua_pushinteger");
    BIND(pcall, "lua_pcallk");
    BIND(string, "lua_tolstring");
#undef BIND
    return true;
}

bool bm_rgon_guard_register(uint8_t *image, void (*logger)(const char *))
{
    HMODULE zhl = GetModuleHandleW(L"libzhl.dll");
    guard_log = logger;
    guard_image = image;
    return zhl && bind_lua(GetModuleHandleW(L"Lua5.3.3r.dll")) &&
        register_hooks((uint8_t *)zhl, (ZhlAdd)(void *)GetProcAddress(zhl, "?Add@FunctionHook@@CAXPBDABVtype_info@@PAXPAPAXH@Z"));
}

static bool overlay_setter(const uint8_t *code, uint8_t *target, uint8_t value)
{
    uint8_t *address;
    memcpy(&address, code + 2, sizeof(address));
    return code[0] == 0xc6 && code[1] == 5 && address == target && code[6] == value &&
           !memcmp(code + 7, "\x33\xc0\xc3", 3);
}

bool bm_rgon_guard_activate(void)
{
    uint8_t *rgon = (uint8_t *)GetModuleHandleW(L"zhlREPENTOGON.dll");
    if (!next_script || !next_command || !next_update || !next_render ||
        !module_size(rgon, MENU_SHOWN + 1) ||
        !overlay_setter(rgon + IMGUI_SHOW, rgon + MENU_SHOWN, 1) ||
        !overlay_setter(rgon + IMGUI_HIDE, rgon + MENU_SHOWN, 0))
        return false;
    menu_shown = rgon + MENU_SHOWN;
    return true;
}

void bm_rgon_guard_room(bool joined)
{
    InterlockedExchange(&session, joined ? InterlockedIncrement(&serial) : 0);
}

bool bm_rgon_guard_ready(void)
{
    return lua_ready && menu_shown && session;
}
