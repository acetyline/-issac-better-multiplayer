#include "../transport/bm_friends.c"

BmGameBuild bm_game_build;
static const uint64_t room = (8ULL << 52) | (0x40000ULL << 32) | 1;
static const uint64_t host = (1ULL << 52) | 42;
static const char *advertised;
static char marker[64];

bool bm_characters_roster(char *text, size_t capacity)
{
    (void)text;
    (void)capacity;
    return false;
}

static const char *__thiscall lobby_data(Matchmaking *self, uint64_t lobby, const char *key)
{
    if (self != stock || lobby != room)
        return "";
    if (!strcmp(key, lobby_key))
        return marker;
    return !strcmp(key, public_key) ? advertised : "";
}

int main(void)
{
    void *methods[20] = {0};
    methods[19] = (void *)lobby_data;
    Matchmaking mock = {methods};
    stock = &mock;
    for (int sync = 0; sync <= 1; ++sync) {
        SetEnvironmentVariableW(L"BETTERMULTIPLAYER_MODSYNC", sync ? L"test" : NULL);
        for (int local = 0; local < BM_BUILD_COUNT; ++local) {
            bm_game_build = (BmGameBuild)local;
            for (int remote = 0; remote < BM_BUILD_COUNT; ++remote) {
                for (int other_sync = 0; other_sync <= 1; ++other_sync) {
                    advertised = other_sync ? sync_protocols[remote] : protocols[remote];
                    snprintf(marker, sizeof(marker), "%s:%llu", advertised, (unsigned long long)host);
                    const bool matches = local == remote && (local == BM_RGON_J273 || sync == other_sync);
                    if (expected_owner(room) != (matches ? host : 0) ||
                        bm_friends_public_lobby(room, host) != (matches && sync && local != BM_RGON_J273)) {
                        fprintf(stderr, "Lobby mismatch %d/%d, sync %d/%d\n", local, remote, sync, other_sync);
                        return 1;
                    }
                    last_notice_room = 0;
                    const bool mixed = (local == BM_RGON_J273) != (remote == BM_RGON_J273);
                    if (bm_friends_check_invite(room) == mixed ||
                        bm_friends_take_notice() != (mixed ? (local == BM_RGON_J273 ?
                            BM_NOTICE_STOCK_HOST : BM_NOTICE_RGON_HOST) : BM_NOTICE_NONE))
                        return 2;
                }
            }
        }
    }
    bm_game_build = BM_RGON_J273;
    last_notice_room = 0;
    snprintf(marker, sizeof(marker), "rgon-112a1:%llu", (unsigned long long)host);
    if (join_lobby(NULL, room) || waiting_join || bm_friends_take_notice() != BM_NOTICE_VERSION)
        return 3;
    if (join_lobby(NULL, room) || bm_friends_take_notice() != BM_NOTICE_NONE)
        return 4;
    waiting_join = room;
    next_probe = 0;
    join_expires = GetTickCount64() + 10000;
    last_notice_room = 0;
    uint64_t owner = 0;
    snprintf(marker, sizeof(marker), "friends-vm:%llu", (unsigned long long)host);
    if (bm_friends_retry_join(&owner) || waiting_join || bm_friends_take_notice() != BM_NOTICE_STOCK_HOST)
        return 5;
    if (request_lobby_list(NULL) || create_lobby(NULL, LOBBY_PUBLIC, 4))
        return 6;
    puts("Lobby protocols, private rooms, mixed invitations and delayed Steam metadata passed.");
    return 0;
}
