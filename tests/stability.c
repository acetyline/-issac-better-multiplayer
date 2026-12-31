#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <windows.h>
#include <stdint.h>
static uint8_t *fixture;
static HMODULE test_module(const WCHAR *name) { return name ? GetModuleHandleW(name) : (HMODULE)fixture; }
#define GetModuleHandleW test_module
#include "../transport/bm_runtime.c"
#undef GetModuleHandleW
#include "../transport/bm_settings.c"
#include "../transport/bm_goodtrip.c"

BmGameBuild bm_game_build;
static uint8_t state[0x50000], device[0x400];
static bool connected;
static unsigned resizes, focuses;

#define CHECK(condition) do { \
    if (!(condition)) { fprintf(stderr, "Line %d: %s\n", __LINE__, #condition); exit(1); } \
} while (0)

static bool __thiscall option(void *section, const char *key, bool fallback)
{
    CHECK(section == NULL && !strcmp(key, "EnableMods"));
    return fallback;
}

static int __cdecl saved_value(char *buffer, size_t size, const char *format, int value)
{
    CHECK(!buffer && !size && format);
    return value;
}

static void test_mod_priority(void)
{
    read_mods_native = option;
    format_native = saved_value;
    for (int disk = 0; disk <= 1; ++disk) {
        for (int host_value = -1; host_value <= 1; ++host_value) {
            mods_override = host_value;
            int session = host_value < 0 ? disk : host_value;
            for (unsigned i = 0; i < 3; ++i) {
                CHECK(read_mods(NULL, "EnableMods", disk) == session);
                CHECK(save_mods(NULL, 0, "%d", session) == disk);
                CHECK(bm_settings_mods_enabled() == session);
            }
        }
    }
    mods_override = -1;
    CHECK(read_mods(NULL, "EnableMods", true));
    CHECK(save_mods(NULL, 0, "%d", 0) == 0 && bm_settings_mods_enabled() == 0);
}

static uint8_t *__thiscall find_device(void *manager)
{
    CHECK(manager == state + BM_NET_MANAGER);
    return connected ? device : NULL;
}

static bool __thiscall confirm(void *handler)
{
    return handler != NULL;
}

static void resize(int width, int height, void *context)
{
    CHECK(width == 800 && height == 600 && context == device);
    ++resizes;
}

static void focus(bool focused, void *context)
{
    CHECK(focused && context == device);
    ++focuses;
}

static void test_disconnect(void)
{
    uint8_t *window, *run;
    uint8_t *devices[] = {device, device, device, device, device};
    uint8_t ***list = (void *)(state + BM_NET_MANAGER);
    list[0] = devices;
    list[1] = devices + 2;
    *(void **)(state + RUNTIME_ROOM) = state;
    *(void **)(device + 0x370) = state;
    app = &window;
    game = &run;
    local_device = find_device;
    desync_ready = confirm;
    resize_native = resize;
    focus_native = focus;
    *(void **)(device + 0x378) = state;
    for (unsigned i = 0; i < 200000; ++i) {
        window = (i & 1) ? state : NULL;
        run = (i & 2) ? state : NULL;
        connected = (i & 4) != 0;
        on_resize(800, 600, device);
        on_focus(true, device);
        CHECK(ready_to_confirm(device) == ((i & 7) == 7));
        CHECK(!ready_to_confirm(NULL));
        CHECK(local_profile(state + BM_NET_MANAGER) == (connected ? state : NULL));
    }
    CHECK(resizes == 100000 && focuses == 100000);
    uint32_t slot = 0;
    state[BM_NET_ACTIVE] = 1;
    *(uint32_t *)(device + 0xc) = 19;
    CHECK(bm_runtime_local_controller(&slot) && slot == 19);
    *(uint32_t *)(device + 0xc) = UINT32_MAX;
    CHECK(!bm_runtime_local_controller(&slot));
    *(uint32_t *)(device + 0xc) = 0;
    CHECK(bm_runtime_local_controller(&slot) && slot == 0);
    state[BM_NET_ACTIVE] = 0;
    CHECK(!bm_runtime_local_controller(&slot));
    CHECK(begin_desync() && desync_devices() == 2);
    list[1] = devices + 5;
    CHECK(!ready_to_confirm(device));
    list[1] = devices + 4;
    CHECK(ready_to_confirm(device));
    devices[2] = NULL;
    CHECK(!begin_desync() && !local_profile(state + BM_NET_MANAGER));
    devices[2] = device;
    *(void **)(device + 0x370) = NULL;
    CHECK(!ready_to_confirm(device));
    *(void **)(device + 0x370) = state;
    *(void **)(state + RUNTIME_ROOM) = NULL;
    CHECK(!begin_desync() && !ready_to_confirm(device));
    list[0] = list[1] = NULL;
}

static unsigned uploads, lines;
static void upload(void) { ++uploads; }
static void __cdecl record_player(unsigned level, const char *format, ...)
{
    CHECK(level == 8 && !strcmp(format, "%s"));
    va_list args;
    va_start(args, format);
    CHECK(!strcmp(va_arg(args, const char *), "Player 1: 100% %s %n"));
    va_end(args);
    ++lines;
}

static void test_reports(void)
{
    uint8_t thread[8] = {0};
    game_log = record_player;
    log_player(8, "Player 1: 100% %s %n");
    CHECK(lines == 1);
    upload_thread = thread;
    upload_native = upload;
    thread[4] = 1;
    upload_report();
    CHECK(uploads == 0);
    thread[4] = 2;
    upload_report();
    CHECK(uploads == 1);
    capture_report(NULL);
    capture_report("desync_screenshot");
}

static int host(void) { return ROLE_HOST; }
static int guest(void) { return 2; }
static bool map_down;
static void *walking;

static bool __thiscall pressed(void *controller, unsigned action)
{
    CHECK(controller && (action == MAP_ACTION || action < 8));
    return action == MAP_ACTION ? map_down : controller == walking && action == 5;
}

static int64_t inputs[3];
static unsigned input_count;

static void __cdecl push_integer(Lua *state, int64_t value)
{
    CHECK(!state && input_count < ARRAYSIZE(inputs));
    inputs[input_count++] = value;
}

static void __cdecl push_bool(Lua *state, int value)
{
    push_integer(state, value);
}

static void test_input(void)
{
    void *methods[DEVICE_PRESSED / sizeof(void *) + 1] = {0};
    methods[DEVICE_PRESSED / sizeof(void *)] = (void *)pressed;
    void **first = methods, **second = methods;
    friend_room_role = guest;
    bm_goodtrip_reset();
    FrameInput local = {.number = 1, .control = 3, .flags = 0x7fff};
    map_down = true;
    CHECK(pack_frame(MAP_ACTION, &local, &first) == NO_WIRE_BIT);
    CHECK(map_held && map_device == &first && !submit_command(85));
    map_down = false;
    pack_frame(MAP_ACTION, &local, &second);
    CHECK(map_held);
    pack_frame(MAP_ACTION, &local, &first);
    CHECK(!map_held && local.control == 3 && local.flags == 0x7fff);
    friend_room_role = host;
    bm_goodtrip_reset();
    walking = &second;
    map_down = true;
    pack_frame(MAP_ACTION, &local, &first);
    pack_frame(MAP_ACTION, &local, &second);
    CHECK(map_device == &first && map_directions == 0 && map_edges == 0);
    walking = &first;
    pack_frame(MAP_ACTION, &local, &first);
    CHECK(map_directions == 32 && map_edges == 32);
    lua_push_bool = push_bool;
    lua_push_integer = push_integer;
    CHECK(input_lua(NULL) == 3 && input_count == 3 && inputs[0] && inputs[1] == 32 && inputs[2] == 32);
    input_count = 0;
    CHECK(input_lua(NULL) == 3 && inputs[1] == 32 && inputs[2] == 0);
    pack_frame(MAP_ACTION, &local, &first);
    CHECK(map_directions == 32 && map_edges == 0);
    map_sample -= 501;
    input_count = 0;
    CHECK(input_lua(NULL) == 1 && input_count == 1 && !inputs[0]);
    walking = &second;
    pack_frame(MAP_ACTION, &local, &second);
    CHECK(map_device == &second && map_edges == 32);
    map_down = false;
    pack_frame(MAP_ACTION, &local, &second);
    CHECK(!map_device && map_edges == 0);
    map_down = true;
    pack_frame(MAP_ACTION, &local, &first);
    map_down = false;
    pack_frame(MAP_ACTION, &local, &first);
    CHECK(!map_device && !map_directions && !map_edges);
    CHECK(submit_command(ITEM_BASE));
    for (unsigned i = 0; i < 5; ++i) {
        FrameInput f = {.number = i, .control = 3, .flags = 0x7fff};
        pack_frame(MAP_ACTION, &f, i ? &second : &first);
        decode_frame(&f);
        CHECK(arrived == (i == 4));
    }
    CHECK(take_command(true) == ITEM_BASE);
    CHECK(take_command(true) == -1);
    for (unsigned cmd = 0; cmd < 32768; ++cmd) {
        bm_goodtrip_reset();
        const unsigned wire = cmd * 2 + __builtin_parity(cmd);
        for (unsigned i = 0; i < WIRE_FRAMES; ++i) {
            FrameInput f = {.number = UINT32_MAX - 1 + i, .control = 3, .flags = 0x7fff};
            pack_symbol(&f, command_symbol(wire, i));
            CHECK((f.control & 3) == 3 && (f.flags & 0x7fff) == 0x7fff);
            decode_frame(&f);
            decode_frame(&f);
        }
        const bool valid = cmd < ITEM_BASE ? cmd / GRID_COUNT != cmd % GRID_COUNT :
                                           cmd < ITEM_BASE + 2 * ITEM_MAX;
        CHECK(arrived == valid && (!valid || arrival == cmd));
    }
}

static void test_runtime_image(const char *path)
{
    fixture = VirtualAlloc(NULL, 0xa00000, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    FILE *input = fopen(path, "rb");
    CHECK(fixture && input && fread(fixture, 1, 0xa00000, input) > 0x900000);
    fclose(input);
    unsigned registration = BM_GAME_RVA(0x5c196c, 0x5c1ffc, 0x5c99cc, 0x5c9bbc);
    unsigned offsets[] = {registration, registration + 0x32,
                          BM_GAME_RVA(0x509df8, 0x50a2e8, 0x5107e8, 0x5109b8)};
    for (unsigned i = 0; i < ARRAYSIZE(offsets); ++i) {
        uint32_t absolute;
        memcpy(&absolute, fixture + offsets[i], 4);
        absolute += (uintptr_t)fixture - 0x400000;
        memcpy(fixture + offsets[i], &absolute, 4);
    }
    fixture[CAPTURE_CALL] = 0;
    CHECK(!bm_runtime_install(NULL) && bm_game_call(fixture, PLAYER_LOG, GAME_LOG));
    fixture[CAPTURE_CALL] = 0xe8;
    CHECK(bm_runtime_install(NULL));
    CHECK(matches_call(fixture + PLAYER_LOG, (void *)log_player));
    CHECK(matches_call(fixture + CAPTURE_CALL, (void *)capture_report));
    CHECK(matches_call(fixture + UPLOAD_CALL, (void *)upload_report));
    CHECK(VirtualFree(fixture, 0, MEM_RELEASE));
    printf("Runtime hooks passed on %s\n", path);
}

int main(int argc, char **argv)
{
    CHECK(argc == 1 || argc == 5);
    const char *notice = "mods/repentogon_3127536138/main.lua";
    const char *translation = "mods/rgon_cn_rep+_3630337418/main.lua";
    CHECK(blocked_mod_script(notice, strlen(notice), NULL));
    CHECK(!blocked_mod_script(translation, strlen(translation), NULL));
    test_mod_priority();
    test_reports();
    for (int build = BM_J511; build <= BM_J527; ++build) {
        bm_game_build = (BmGameBuild)build;
        resizes = focuses = input_count = 0;
        test_disconnect();
        test_input();
        if (argc == 5) test_runtime_image(argv[build + 1]);
    }
    puts("Mod settings, device, window, recovery and lockstep tests passed.");
    return 0;
}
