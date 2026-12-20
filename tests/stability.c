#include <stdio.h>
#include <stdlib.h>
#include "../transport/bm_runtime.c"
#include "../transport/bm_goodtrip.c"

bool bm_game_j514;
static uint8_t state[0x50000], device[0x400];
static bool connected;
static unsigned resizes, focuses;

#define CHECK(condition) do { \
    if (!(condition)) { fprintf(stderr, "Line %d: %s\n", __LINE__, #condition); exit(1); } \
} while (0)

static uint8_t *__thiscall find_device(void *manager)
{
    CHECK(manager == state + 0x4b6a8);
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
    app = &window;
    game = &run;
    local_device = find_device;
    desync_ready = confirm;
    resize_native = resize;
    focus_native = focus;
    *(void **)(device + 0x378) = state;
    for (unsigned i = 0; i < 200000; ++i) {
        window = (i & 1) ? state : NULL;
        run = (i & 2) ? device : NULL;
        connected = (i & 4) != 0;
        on_resize(800, 600, device);
        on_focus(true, device);
        CHECK(ready_to_confirm(device) == ((i & 7) == 7));
        CHECK(!ready_to_confirm(NULL));
        CHECK(local_profile(state + 0x4b6a8) == (connected ? state : NULL));
    }
    CHECK(resizes == 100000 && focuses == 100000);
}

static int host(void) { return ROLE_HOST; }
static int guest(void) { return 2; }
static bool map_down;

static bool __thiscall pressed(void *controller, unsigned action)
{
    CHECK(controller && action == MAP_ACTION);
    return map_down;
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

int main(void)
{
    test_disconnect();
    test_input();
    puts("Device, window, recovery and lockstep tests passed.");
    return 0;
}
