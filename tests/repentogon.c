#define BM_REPENTOGON
#include <windows.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"Line %d: %s\n", __LINE__, #x); exit(1); } } while (0)
static uint8_t *fixture;
static HMODULE test_module(const WCHAR *name) { return name ? GetModuleHandleW(name) : (HMODULE)fixture; }
#define GetModuleHandleW test_module
#include "../transport/bm_friends.c"
#include "../transport/bm_rgon_guard.c"
#include "../transport/bm_repentogon.c"
#include "../transport/bm_room_recovery.c"
#undef GetModuleHandleW

BmGameBuild bm_game_build = BM_RGON_J273;
static uint8_t manager[0x50000];
static ModEntry first, second;
static ModEntry *entries[] = {&first, &second};
static const uint64_t host_id = (1ULL << 52) | 123, guest_id = (1ULL << 52) | 456;
static const uint64_t room_id = (8ULL << 52) | (0x40000ULL << 32) | 7;
static char marker[64], tag[16], ready[8], roster[ROSTER_PART_SIZE];

static uint64_t __thiscall create(Matchmaking *self, int type, int size)
{
    CHECK(self == stock && type == LOBBY_FRIENDS && size == 4);
    return 100;
}

static uint64_t __thiscall join(Matchmaking *self, uint64_t lobby)
{
    CHECK(self == stock && lobby == room_id);
    return 101;
}

static uint64_t *__thiscall owner(Matchmaking *self, uint64_t *out, uint64_t lobby)
{
    CHECK(self == stock && lobby == room_id);
    *out = host_id;
    return out;
}

static bool __thiscall publish(Matchmaking *self, uint64_t lobby, const char *key, const char *value)
{
    CHECK(self == stock && lobby == room_id && !strcmp(key, lobby_key));
    CHECK(strlen(value) < sizeof(marker));
    strcpy(marker, value);
    return true;
}

static const char *__thiscall read_marker(Matchmaking *self, uint64_t lobby, const char *key)
{
    CHECK(self == stock && lobby == room_id && !strcmp(key, lobby_key));
    return marker;
}

static void __thiscall member_write(Matchmaking *self, uint64_t lobby, const char *key, const char *value)
{
    CHECK(self == stock && lobby == room_id);
    if (!strcmp(key, member_key)) snprintf(tag, sizeof(tag), "%s", value);
    else if (!strcmp(key, sync_member)) snprintf(ready, sizeof(ready), "%s", value);
    else if (!strcmp(key, "bm_j511_roster_0")) snprintf(roster, sizeof(roster), "%s", value);
    else CHECK(false);
}

static const char *__thiscall member_read(Matchmaking *self, uint64_t lobby, uint64_t user, const char *key)
{
    CHECK(self == stock && lobby == room_id && user == host_id);
    if (!strcmp(key, member_key)) return tag;
    if (!strcmp(key, sync_member)) return ready;
    return roster;
}

static void test_room(void)
{
    void *vtable[38] = { [13]=create, [14]=join, [19]=read_marker, [20]=publish,
                         [24]=member_read, [25]=member_write, [35]=owner };
    Matchmaking mock = {vtable};
    CHECK(bm_verify_matchmaking(&mock) == &wrapper);
    CHECK(create_lobby(NULL, LOBBY_FRIENDS, 4) == 100);
    CHECK(bm_accept_friends_lobby(room_id, host_id));
    CHECK(!strncmp(marker, "rgon-113a2:", 11) && !strcmp(tag, "rgon-113a2"));
    active = true;
    bm_repentogon_room(room_id);
    CHECK(!bm_repentogon_profile_ready() && !*ready && bm_friends_take_notice() == BM_NOTICE_GUARD);
    static uint8_t overlay;
    menu_shown = &overlay;
    lua_ready = true;
    bm_repentogon_room(room_id);
    CHECK(bm_repentogon_profile_ready());
    CHECK(!strcmp(ready, "2") && !strcmp(roster, "13:1233:1.0"));
    bm_forget_friends_lobby(room_id);
    bm_repentogon_room(0);
    CHECK(!bm_repentogon_profile_ready());

    marker[9] = '1';
    CHECK(!bm_friends_check_invite(room_id) && bm_friends_take_notice() == BM_NOTICE_VERSION);
    marker[9] = '2';
    last_notice_room = 0;
    CHECK(join_lobby(NULL, room_id) == 101);
    CHECK(bm_accept_friends_lobby(room_id, guest_id));
    CHECK(bm_friends_member_marked(room_id, host_id));
    CHECK(bm_friends_room_marked(room_id, host_id));
    CHECK(bm_friends_synced(room_id, host_id));
    roster[10] = '2';
    CHECK(!bm_friends_synced(room_id, host_id) && bm_friends_take_notice() == BM_NOTICE_MODS);
    strcpy(tag, "friends-vm");
    last_notice_room = 0;
    CHECK(!bm_friends_member_marked(room_id, host_id) && bm_friends_take_notice() == BM_NOTICE_MEMBER);
    *tag = 0;
    last_notice_room = 0;
    CHECK(!bm_friends_member_marked(room_id, host_id) && bm_friends_take_notice() == BM_NOTICE_NONE);
    untagged_since -= 9000;
    CHECK(!bm_friends_member_marked(room_id, host_id) && bm_friends_take_notice() == BM_NOTICE_MEMBER);
    CHECK(!bm_friends_member_marked(room_id, host_id) && bm_friends_take_notice() == BM_NOTICE_NONE);
    bm_forget_friends_lobby(room_id);
    CHECK(!bm_friends_room_marked(room_id, host_id));
    stock = NULL;
}

static void test_mods(void)
{
    *(uint8_t **)(game + MANAGER) = manager;
    manager[MODS_ENABLED] = 1;
    ModEntry ***list = (ModEntry ***)(manager + MODS);
    list[0] = entries;
    list[1] = entries + 2;
    first.loaded = true;
    first.id = (ModString){ .small="123", .length=3, .capacity=15 };
    first.version = (ModString){ .small="1.0", .length=3, .capacity=15 };
    second.directory = (ModString){ .heap="local_mod_directory", .length=19, .capacity=31 };
    char out[128];
    CHECK(bm_repentogon_roster(out, sizeof(out)) && !strcmp(out, "13:1233:1.0"));
    CHECK(!bm_repentogon_roster(out, 9));
    second.loaded = true;
    CHECK(bm_repentogon_roster(out, sizeof(out)) && !strcmp(out, "13:1233:1.019:local_mod_directory0:"));
    second.directory.capacity = 15;
    CHECK(!bm_repentogon_roster(out, sizeof(out)));
    second.id = (ModString){ .small="3127536138", .length=10, .capacity=15 };
    CHECK(bm_repentogon_roster(out, sizeof(out)) && !strcmp(out, "13:1233:1.0"));
    second.loaded = false;
    unsigned menu[0x234 / 4] = {0};
    unsigned *state = &menu[0x230 / 4];
    for (unsigned i = 0; i < 5; ++i) {
        *state = i;
        CHECK(select_online(menu) == (i == 1 ? 4 : i == 0 ? 2 : i));
    }
}

static float point[2] = {18, -42};
static unsigned lookups, reports;
static void *__thiscall mock_lookup(void *state, const char *name)
{
    CHECK(state);
    ++lookups;
    return strcmp(name, "present") ? NULL : point;
}

static void record_menu(const char *text)
{
    CHECK(strstr(text, "J273"));
    ++reports;
}

static void test_menu(void)
{
    unsigned menu[0x23c / 4] = {0};
    unsigned *choice = &menu[0x230 / 4];
    get_layer = get_position = mock_lookup;
    menu_log = record_menu;
    *choice = UINT_MAX;
    uint8_t *layer = online_back_layer(menu + 1, "BackKey");
    CHECK(layer && *choice == 2);
    layer[0x74] = 1;
    CHECK(online_back_layer(menu + 1, "present") == point);
    void *animation[4] = {menu, NULL, NULL, NULL};
    CHECK(online_position(NULL, "BackButton") != point);
    const char *names[] = {"Doodle Position", "BackButton", "Descriptor Position"};
    for (unsigned i = 0; i < ARRAYSIZE(names); ++i) {
        float *xy = online_position(animation, names[i]);
        CHECK(xy && xy[0] == 0 && xy[1] == 0);
    }
    animation[1] = menu;
    CHECK(online_position(animation, "present") != point && lookups == 2);
    animation[3] = menu;
    CHECK(online_position(animation, "present") == point);
    CHECK(online_position(animation, "BackButton") != point && lookups == 4 && reports == 5);
}

static void test_layout(const char *file)
{
    FILE *input = fopen(file, "rb");
    CHECK(input && fread(fixture, 1, 0x88d000, input) == 0x88d000);
    fclose(input);
    const IMAGE_NT_HEADERS32 *pe = (void *)(fixture + 0x138);
    CHECK(pe->FileHeader.TimeDateStamp == 0x68154d8d);
    CHECK(!memcmp(game + ONLINE_CURSOR, "\x6a\x00\x6a\xff\x6a\x16", 6));
    CHECK(!memcmp(game + JOIN, "\x55\x8b\xec\x6a\xff", 5));
    CHECK(!memcmp(game + ONLINE_RENDER, game + JOIN, 5));
    CHECK(!menu_layout());
    // Emulate ZHL's two method redirects and its six-byte cursor patch on the mapped image.
    game[ONLINE_CURSOR] = game[JOIN] = game[ONLINE_RENDER] = 0xe9;
    game[ONLINE_CURSOR + 5] = 0x90;
    for (unsigned i = 0; i < 2; ++i) {
        uint8_t *slot = game + (i ? 0x4e827f : 0x4f431c);
        uint32_t value;
        memcpy(&value, slot, 4);
        value += (uintptr_t)game - 0x400000;
        memcpy(slot, &value, 4);
    }
    CHECK(menu_layout());
    game[DESCRIPTION_BRANCH] = 0x74;
    CHECK(!open_friends() && game[JOIN] == 0xe9 && game[BACK_BRANCH] == 0x75);
    game[DESCRIPTION_BRANCH] = 0x75;
    game[START_B] = 0;
    CHECK(!open_friends() && game[JOIN] == 0xe9);
    game[START_B] = 0xe8;
    CHECK(bm_friends_install_cancel() && open_friends());
    CHECK(!memcmp(game + ONLINE_CURSOR, "\x6a\x00\x6a\xff\x6a\x16", 6));
    CHECK(!memcmp(game + JOIN, "\x55\x8b\xec\x6a\xff", 5));
    CHECK(!memcmp(game + ONLINE_RENDER, game + JOIN, 5));
    CHECK(bm_game_call(game, START_A, (uint32_t)((uintptr_t)start_when_ready - (uintptr_t)game)));
    CHECK(bm_game_call(game, START_B, (uint32_t)((uintptr_t)start_when_ready - (uintptr_t)game)));
    CHECK(bm_game_call(game, JOIN_CHECK, (uint32_t)((uintptr_t)private_mod_check - (uintptr_t)game)));
    CHECK(bm_game_call(game, MENU_CHECK, (uint32_t)((uintptr_t)private_mod_check - (uintptr_t)game)));
    CHECK(bm_game_call(game, BACK_LAYER, (uint32_t)((uintptr_t)online_back_layer - (uintptr_t)game)));
    const unsigned positions[] = { DOODLE, BACK_BUTTON, DESCRIPTION };
    for (unsigned i = 0; i < ARRAYSIZE(positions); ++i)
        CHECK(bm_game_call(game, positions[i], (uint32_t)((uintptr_t)online_position - (uintptr_t)game)));
    CHECK(game[DOODLE_BRANCH + 1] == 0xe9 && game[BACK_BRANCH] == 0xeb && game[DESCRIPTION_BRANCH] == 0xeb);
    CHECK(!open_friends());
    puts("J273 menu, invite, cancellation, item buffer and both start sites passed.");
}

int main(int argc, char **argv)
{
    fixture = VirtualAlloc(NULL, 0x88d000, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    game = fixture;
    CHECK(fixture);
    if (argc == 2) test_layout(argv[1]);
    test_menu();
    test_mods();
    test_room();
    CHECK(VirtualFree(fixture, 0, MEM_RELEASE));
    puts("REPENTOGON mod list, host, guest and mixed members passed.");
    return 0;
}
