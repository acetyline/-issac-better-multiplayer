#include <windows.h>
#include <stdint.h>
#include <string.h>

#include "bm_game_build.h"
#include "bm_runtime.h"

#define LOCAL_DEVICE BM_GAME_RVA(0x51afa0, 0x51b4a0, 0x521b60, 0x521d50)
#define DESYNC_READY BM_GAME_RVA(0x50ac70, 0x50b160, 0x511660, 0x511830)
#define RESIZE BM_GAME_RVA(0x5c1050, 0x5c16e0, 0x5c90b0, 0x5c92a0)
#define FOCUS BM_GAME_RVA(0x5c10b0, 0x5c1740, 0x5c9110, 0x5c9300)

static uint8_t *const *app, *const *game;
static uint8_t *(__thiscall *local_device)(void *);
static bool (__thiscall *desync_ready)(void *);
static void (__cdecl *resize_native)(int, int, void *);
static void (__cdecl *focus_native)(bool, void *);

// A remote player can remain in the device list after local input disconnects.
static void *__thiscall local_profile(void *manager)
{
    const uint8_t *device = local_device(manager);
    return device ? *(void *const *)(device + 0x378) : NULL;
}

static bool __cdecl device_available(void)
{
    return *game && *app && local_device(*app + BM_NET_MANAGER);
}

static bool __thiscall ready_to_confirm(void *handler)
{
    return device_available() && desync_ready(handler);
}

static void __cdecl on_resize(int width, int height, void *context)
{
    if (*app)
        resize_native(width, height, context);
}

static void __cdecl on_focus(bool focused, void *context)
{
    if (*app)
        focus_native(focused, context);
}

static bool replace(uint8_t *site, const void *bytes, size_t size)
{
    DWORD access, discarded;
    if (!VirtualProtect(site, size, PAGE_EXECUTE_READWRITE, &access))
        return false;
    memcpy(site, bytes, size);
    FlushInstructionCache(GetCurrentProcess(), site, size);
    VirtualProtect(site, size, access, &discarded);
    return true;
}

static bool matches_call(const uint8_t *site, const uint8_t *target)
{
    uint32_t delta;
    memcpy(&delta, site + 1, sizeof(delta));
    return site[0] == 0xe8 && delta == (uintptr_t)target - (uintptr_t)(site + 5);
}

static bool route(uint8_t *site, uintptr_t target, const uint8_t *tail, size_t length)
{
    uint8_t bytes[11] = { 0xe8 };
    uint32_t delta = target - (uintptr_t)(site + 5);
    memcpy(bytes + 1, &delta, sizeof(delta));
    if (length)
        memcpy(bytes + 5, tail, length);
    return replace(site, bytes, 5 + length);
}

static bool register_handler(uint8_t *site, uintptr_t original, uintptr_t handler)
{
    return !memcmp(site, "\xc7\x85\xcc\xfe\xff\xff", 6) &&
           !memcmp(site + 6, &original, sizeof(original)) &&
           replace(site + 6, &handler, sizeof(handler));
}

bool bm_runtime_install(void)
{
    uint8_t *image = (uint8_t *)GetModuleHandleW(NULL);
    const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)image;
    const IMAGE_NT_HEADERS32 *pe = (const IMAGE_NT_HEADERS32 *)(image + dos->e_lfanew);
    if (pe->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR32_MAGIC ||
        pe->OptionalHeader.SizeOfImage < BM_APP_OBJECT + 4 ||
        pe->FileHeader.TimeDateStamp != BM_GAME_RVA(0x6b01d5e1, 0x6b0775bf, 0x6b2c6ab9, 0x6b2e00d5))
        return false;

    app = (uint8_t *const *)(image + BM_APP_OBJECT);
    game = (uint8_t *const *)(image + BM_GAME_OBJECT);
    local_device = (void *)(image + LOCAL_DEVICE);
    desync_ready = (void *)(image + DESYNC_READY);
    resize_native = (void *)(image + RESIZE);
    focus_native = (void *)(image + FOCUS);

    uint8_t *registration = image + BM_GAME_RVA(0x5c1966, 0x5c1ff6, 0x5c99c6, 0x5c9bb6);
    bool ok = register_handler(registration, (uintptr_t)resize_native, (uintptr_t)on_resize);
    ok &= register_handler(registration + 0x32, (uintptr_t)focus_native, (uintptr_t)on_focus);

    // Keep the game's existing profile-null branch and its controller sentinel.
    const unsigned sites[] = {
        BM_SINCE_522(0x250ef, 0x2510f), BM_SINCE_522(0x301456, 0x306af6),
        BM_GAME_RVA(0x461b2b, 0x461a0b, 0x4680bb, 0x46831b), BM_GAME_RVA(0x549e10, 0x54a330, 0x550986, 0x550b66)
    };
    for (unsigned i = 0; i < ARRAYSIZE(sites); ++i) {
        uint8_t *site = image + sites[i];
        const bool ebx = i == 1;
        const char *read = ebx ? "\x8b\x98\x78\x03\x00\x00\x85\xdb\x74" :
                                 "\x8b\x80\x78\x03\x00\x00\x85\xc0\x74";
        const uint8_t *tail = (const uint8_t *)(ebx ? "\x8b\xd8\x90\x90\x90\x90" :
                                                      "\x90\x90\x90\x90\x90\x90");
        ok &= matches_call(site, image + LOCAL_DEVICE) && !memcmp(site + 5, read, 9) &&
              route(site, (uintptr_t)local_profile, tail, 6);
    }

    // Use the native wait paths until both the game and local input are ready.
    uint8_t *confirm = image + BM_GAME_RVA(0x508e88, 0x509378, 0x50f878, 0x50fa48);
    ok &= matches_call(confirm, image + DESYNC_READY) && !memcmp(confirm + 5, "\x84\xc0\x0f\x84", 4) &&
          route(confirm, (uintptr_t)ready_to_confirm, NULL, 0);
    uint8_t *begin = image + BM_GAME_RVA(0x509df6, 0x50a2e6, 0x5107e6, 0x5109b6);
    ok &= !memcmp(begin, "\x83\x3d", 2) && !memcmp(begin + 2, &game, 4) &&
          !memcmp(begin + 6, "\x00\x0f\x84\x45\x06\x00\x00", 7) &&
          route(begin, (uintptr_t)device_available, (const uint8_t *)"\x84\xc0", 2);
    return ok;
}
