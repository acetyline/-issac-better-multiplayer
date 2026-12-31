#include <windows.h>
static ULONGLONG now_ms;
#define GetTickCount64() now_ms
#include "../transport/bm_transport.c"
#undef GetTickCount64

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Line %d: %s\n", __LINE__, #x); exit(1); } } while (0)
static SteamMessage packets[5];
static unsigned releases[ARRAYSIZE(packets)];
static unsigned batches;

static void __cdecl identity(SteamIdentity *out, uint64_t id)
{
    memcpy(out, &id, sizeof(id));
}

static uint64_t __cdecl sender(const SteamIdentity *in)
{
    uint64_t id;
    memcpy(&id, in, sizeof(id));
    return id;
}

static int __cdecl receive(void *net, int channel, SteamMessage **out, int capacity)
{
    (void)net;
    if (channel != BM_DATA_CHANNEL || batches) return 0;
    CHECK(capacity >= (int)ARRAYSIZE(packets));
    ++batches;
    for (unsigned i = 0; i < ARRAYSIZE(packets); ++i) out[i] = &packets[i];
    return ARRAYSIZE(packets);
}

static void __cdecl release(SteamMessage *message)
{
    CHECK(++releases[message - packets] == 1);
}

static bool __cdecl close_channel(void *net, const SteamIdentity *id, int channel)
{
    (void)net;
    CHECK(sender(id) && channel >= BM_DATA_CHANNEL && channel <= BM_MODSYNC_CHANNEL);
    return true;
}

int main(void)
{
    InitializeCriticalSection(&queue_lock);
    local_user = 1;
    active_lobby = 11;
    room = (Room){.has_local = true, .count = 3, .allowed = 6, .members = {1, 2, 3}, .expires = 60000};
    set_identity = identity;
    get_identity = sender;
    receive_messages = receive;
    release_message = release;
    close_message_channel = close_channel;
    adapter_ready = 1;
    const unsigned ids[] = {2, 3, 2, 3, 4};
    char payload[] = "abcde", value = 0;
    for (unsigned i = 0; i < ARRAYSIZE(packets); ++i) {
        packets[i].data = payload + i;
        packets[i].size = 1;
        identity(&packets[i].peer, ids[i]);
    }
    uint32_t size;
    uint64_t peer;
    CHECK(adapter_available(NULL, &size, 0) && size == 1 && releases[4]);
    now_ms += 12000;
    CHECK(adapter_available(NULL, &size, 0) && size == 1);
    CHECK(adapter_read(NULL, &value, 1, &size, &peer, 0) && value == 'a' && peer == 2);
    CHECK(adapter_close(NULL, 2) && releases[0] && releases[2] && !releases[1]);
    now_ms += 26000;
    CHECK(adapter_read(NULL, &value, 1, &size, &peer, 0) && value == 'b' && peer == 3);
    CHECK(!releases[3]);
    change_lobby(12);
    CHECK(!incoming_count && !incoming_head && releases[3]);
    CHECK(!adapter_available(NULL, &size, 0) && !size);
    DeleteCriticalSection(&queue_lock);
    puts("Receive order after long pauses, departure, membership and room change passed.");
    return 0;
}
