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
                    const bool matches = local == remote && sync == other_sync;
                    if (expected_owner(room) != (matches ? host : 0) ||
                        bm_friends_public_lobby(room, host) != (matches && sync)) {
                        fprintf(stderr, "Lobby mismatch %d/%d, sync %d/%d\n", local, remote, sync, other_sync);
                        return 1;
                    }
                }
            }
        }
    }
    puts("Lobby build and mod sync compatibility passed.");
    return 0;
}
