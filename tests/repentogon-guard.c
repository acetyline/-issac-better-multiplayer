#include "../transport/bm_rgon_guard.c"
#include <stdio.h>
#include <stdlib.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Line %d: %s\n", __LINE__, #x); exit(1); } } while (0)

static RgonLua *state;
static uint8_t instance[GAME_CONSOLE + 4];
static unsigned hooks, commands, renders, updates;
static int64_t (__cdecl *to_integer)(RgonLua *, int, int *);
static int (__cdecl *load_file)(RgonLua *, const char *, const char *);

static void log_line(const char *s) { puts(s); }

static void run_file(const char *name)
{
    int rc = load_file(state, name, "t");
    if (!rc) rc = api.pcall(state, 0, 0, 0, 0, NULL);
    if (rc) fprintf(stderr, "%s\n", api.string(state, -1, NULL));
    CHECK(rc == 0);
}

static bool __thiscall load_main(void *engine, const char *path)
{
    CHECK(*(RgonLua **)((uint8_t *)engine + LUA_STATE) == state);
    CHECK(!strcmp(path, "resources/scripts/main_ex.lua"));
    run_file("tests/repentogon-fixture.lua");
    CHECK(!api.load(state, "debug = nil", 11, "fixture", "t"));
    CHECK(!api.pcall(state, 0, 0, 0, 0, NULL));
    return true;
}

static void __thiscall command(void *self, CommandString *input, void *out, void *player)
{
    CHECK(self == instance && input && !out && !player);
    ++commands;
}

static void __thiscall render(void *manager)
{
    CHECK(manager == instance && drawing);
    CHECK(!session || !*menu_shown);
    ++renders;
}

static void __stdcall update(bool arg)
{
    CHECK(arg && (!session || !*menu_shown));
    ++updates;
}

static void __cdecl add_hook(const char *name, const void *type, void *fn, void **original, int priority)
{
    CHECK(type && fn && priority < -9999);
    if (!strcmp(name, "LuaEngine::RunBundledScript")) *original = load_main;
    else if (!strcmp(name, "Console::RunCommand")) *original = command;
    else if (!strcmp(name, "Manager::Update")) *original = update;
    else if (!strcmp(name, "Manager::Render")) *original = render;
    else CHECK(false);
    ++hooks;
}

static void test_native(void)
{
    uint8_t shown = 1;
    menu_shown = &shown;
    int *console = (int *)(instance + GAME_CONSOLE);
    unsigned *flags = (unsigned *)(instance + GAME_DEBUG);
    *flags = 0x3fff;
    *console = 2;
    manager_update(true);
    CHECK(shown && *console == 2 && *flags == 0x3fff);
    bm_rgon_guard_room(true);
    manager_render(instance);
    CHECK(!shown && *console == 0 && !drawing && renders == 1);
    shown = 1;
    *console = 2;
    manager_update(true);
    CHECK(!shown && *console == 0 && updates == 2 && *flags == (0x3fff & ~0x38c));
    *console = 1;
    manager_update(true);
    CHECK(*console == 1);
    const char *lines[] = {"help", "reloadshaders", "luareset", "stage 5", "g c1", "help\nrestart",
                           "macro item", "l Game():End(1)", "seed ABCD EFGH", "reloadshaders\nluareset"};
    for (unsigned i = 0; i < ARRAYSIZE(lines); ++i) {
        unsigned n = strlen(lines[i]);
        CommandString in = {.length = n, .capacity = n < 16 ? 15 : 31};
        if (n < 16) memcpy(in.small, lines[i], n + 1);
        else in.heap = lines[i];
        run_command(instance, &in, NULL, NULL);
    }
    CHECK(commands == 2);
    bm_rgon_guard_room(false);
    CommandString restart = {.length=7, .capacity=15, .small="restart"};
    run_command(instance, &restart, NULL, NULL);
    CHECK(commands == 3);
    menu_shown = NULL;
}

static int __cdecl set_room(RgonLua *L)
{
    bm_rgon_guard_room(to_integer(L, 1, NULL) != 0);
    return 0;
}

static int __cdecl set_frame(RgonLua *L)
{
    *(unsigned *)(instance + GAME_FRAME) = to_integer(L, 1, NULL);
    drawing = to_integer(L, 2, NULL);
    *(unsigned *)(instance + GAME_SEED) = to_integer(L, 3, NULL);
    return 0;
}

int main(int argc, char **argv)
{
    CHECK(argc >= 2);
    CHECK(SetDllDirectoryA(argv[1]));
    // Reproduce the launcher's Lua environment only inside this isolated test process.
    CHECK(SetEnvironmentVariableA("LAUNCHED_BY_RGONLAUNCHER", "1"));
    HMODULE lua = LoadLibraryA("Lua5.3.3r.dll");
    CHECK(SetEnvironmentVariableA("LAUNCHED_BY_RGONLAUNCHER", NULL));
    HMODULE zhl = LoadLibraryExA("libzhl.dll", NULL, DONT_RESOLVE_DLL_REFERENCES);
    HMODULE rgon = LoadLibraryExA("zhlREPENTOGON.dll", NULL, DONT_RESOLVE_DLL_REFERENCES);
    CHECK(zhl && rgon && bind_lua(lua));
    CHECK(GetProcAddress(zhl, "?Add@FunctionHook@@CAXPBDABVtype_info@@PAXPAPAXH@Z"));
    CHECK(register_hooks((uint8_t *)zhl, add_hook) && hooks == 4);
    CHECK(bm_rgon_guard_activate());
    uint8_t *overlay = menu_shown;
    guard_log = log_line;
    guard_image = VirtualAlloc(NULL, 0x88d000, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    CHECK(guard_image);
    *(uint8_t **)(guard_image + J273_GAME) = instance;
    test_native();
    menu_shown = overlay;
    RgonLua *(__cdecl *create)(void) = (void *)GetProcAddress(lua, "luaL_newstate");
    void (__cdecl *open)(RgonLua *) = (void *)GetProcAddress(lua, "luaL_openlibs");
    void (__cdecl *close)(RgonLua *) = (void *)GetProcAddress(lua, "lua_close");
    void (__cdecl *setglobal)(RgonLua *, const char *) = (void *)GetProcAddress(lua, "lua_setglobal");
    to_integer = (void *)GetProcAddress(lua, "lua_tointegerx");
    load_file = (void *)GetProcAddress(lua, "luaL_loadfilex");
    CHECK(create && open && close && setglobal && to_integer && load_file);
    for (unsigned i = 0; i < 2; ++i) {
        state = create();
        CHECK(state);
        open(state);
        api.pushfn(state, set_room, 0);
        setglobal(state, "SetRoom");
        api.pushfn(state, set_frame, 0);
        setglobal(state, "SetFrame");
        uint8_t engine[LUA_STATE + 4] = {0};
        *(RgonLua **)(engine + LUA_STATE) = state;
        CHECK(run_bundled(engine, "resources/scripts/main_ex.lua") && lua_ready && api.gettop(state) == 0);
        for (int k = 2; k < argc; ++k) run_file(argv[k]);
        run_file("tests/repentogon-guard.lua");
        CHECK(!session && api.gettop(state) == 0);
        close(state);
    }
    CHECK(VirtualFree(guard_image, 0, MEM_RELEASE));
    puts("1.1.3a hook descriptors, overlay layout, native command policy, real Lua runtime and reload passed.");
    return 0;
}
