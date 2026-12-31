#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "bm_game_build.h"
#include "bm_runtime.h"

#define LOCAL_DEVICE BM_GAME_RVA(0x51afa0, 0x51b4a0, 0x521b60, 0x521d50)
#define DESYNC_READY BM_GAME_RVA(0x50ac70, 0x50b160, 0x511660, 0x511830)
#define RESIZE BM_GAME_RVA(0x5c1050, 0x5c16e0, 0x5c90b0, 0x5c92a0)
#define FOCUS BM_GAME_RVA(0x5c10b0, 0x5c1740, 0x5c9110, 0x5c9300)
#define PLAYER_LOG BM_GAME_RVA(0x50ceb2, 0x50d3a2, 0x5138a2, 0x513a72)
#define GAME_LOG BM_GAME_RVA(0x62a590, 0x62ac20, 0x6326a0, 0x632880)
#define CAPTURE_CALL BM_GAME_RVA(0x5117b5, 0x511ca5, 0x5181a5, 0x518385)
#define CAPTURE BM_GAME_RVA(0x5feb80, 0x5ff1e0, 0x606d80, 0x606f60)
#define UPLOAD_CALL BM_GAME_RVA(0x51185b, 0x511d4b, 0x51824b, 0x51842b)
#define UPLOAD BM_GAME_RVA(0x513700, 0x513bf0, 0x51a0f0, 0x51a2e0)
#define UPLOAD_THREAD BM_GAME_RVA(0x85d3a8, 0x85e3a8, 0x8674c8, 0x8674c8)
enum { RUNTIME_ROOM = 0x18300, MAX_DEVICES = 4 };

static uint8_t *const *app, *const *game;
static uint8_t *(__thiscall *local_device)(void *);
static bool (__thiscall *desync_ready)(void *);
static void (__cdecl *resize_native)(int, int, void *);
static void (__cdecl *focus_native)(bool, void *);
static void (*runtime_log)(const char *);
static void (__cdecl *game_log)(unsigned, const char *, ...);
static void (__thiscall *capture_native)(const char *);
static void (__cdecl *upload_native)(void);
static volatile uint8_t *upload_thread;

static unsigned device_count(const uint8_t *manager)
{
    if (!manager) return 0;
    uint8_t *const *const *list = (uint8_t *const *const *)manager;
    uintptr_t bytes = (uintptr_t)list[1] - (uintptr_t)list[0];
    if (!list[0] || bytes > MAX_DEVICES * sizeof(void *) || bytes % sizeof(void *)) return 0;
    unsigned count = bytes / sizeof(void *);
    for (unsigned i = 0; i < count; ++i)
        if (!list[0][i] || !*(void *const *)(list[0][i] + 0x370)) return 0;
    return count;
}

// A remote player can remain in the device list after local input disconnects.
static void *__thiscall local_profile(void *manager)
{
    const uint8_t *device = device_count(manager) ? local_device(manager) : NULL;
    return device ? *(void *const *)(device + 0x378) : NULL;
}

static unsigned desync_devices(void)
{
    if (!*game || !*app || !*(void *const *)(*game + RUNTIME_ROOM)) return 0;
    uint8_t *manager = *app + BM_NET_MANAGER;
    unsigned count = device_count(manager);
    return count && local_device(manager) ? count : 0;
}

bool bm_runtime_local_controller(uint32_t *controller)
{
    if (!app || !*app || !(*app)[BM_NET_ACTIVE] || !local_device) return false;
    uint8_t *manager = *app + BM_NET_MANAGER;
    const uint8_t *device = device_count(manager) ? local_device(manager) : NULL;
    if (!device) return false;
    // IsIdxLocalPlayer compares ControllerIndex with the device's slot at +0xc.
    memcpy(controller, device + 0xc, sizeof(*controller));
    return *controller != UINT32_MAX;
}

static bool __cdecl begin_desync(void)
{
    unsigned count = desync_devices();
    if (runtime_log) {
        char line[112];
        snprintf(line, sizeof(line), "DESYNC detected, frame=%u ready_devices=%u.\r\n",
                 *app ? *(const unsigned *)(*app + BM_NET_FRAME) : 0, count);
        runtime_log(line);
    }
    return count != 0;
}

static bool __thiscall ready_to_confirm(void *handler)
{
    if (!handler || !desync_devices() || !desync_ready(handler)) return false;
    if (runtime_log) runtime_log("DESYNC preparing local report.\r\n");
    return true;
}

static void __cdecl log_player(unsigned level, const char *line)
{
    // The game has already expanded this line with the Steam display name.
    game_log(level, "%s", line);
}

static bool capture_ready(void)
{
    HMODULE gl = GetModuleHandleW(L"opengl32.dll");
    HDC (WINAPI *current_dc)(void) = gl ? (void *)GetProcAddress(gl, "wglGetCurrentDC") : NULL;
    HDC dc = current_dc ? current_dc() : NULL;
    HWND window = dc ? WindowFromDC(dc) : NULL;
    RECT rect;
    return window && !IsIconic(window) && GetClientRect(window, &rect) &&
           rect.right > 0 && rect.bottom > 0;
}

static void __thiscall capture_report(const char *path)
{
    if (path && *path && capture_ready()) {
        if (runtime_log) runtime_log("DESYNC saving screenshot.\r\n");
        capture_native(path);
    } else if (runtime_log) {
        runtime_log("DESYNC screenshot skipped, inactive rendering surface.\r\n");
    }
    if (runtime_log) runtime_log("DESYNC saving RNG history.\r\n");
}

static void __cdecl upload_report(void)
{
    // Native Thread::IsRunning reads the low bit of the thread flags.
    if (upload_thread[4] & 1) {
        if (runtime_log) runtime_log("DESYNC prior report upload still active, kept report locally.\r\n");
        return;
    }
    if (runtime_log) runtime_log("DESYNC starting report upload.\r\n");
    upload_native();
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

bool bm_runtime_install(void (*report)(const char *))
{
    uint8_t *image = (uint8_t *)GetModuleHandleW(NULL);
    const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)image;
    const IMAGE_NT_HEADERS32 *pe = (const IMAGE_NT_HEADERS32 *)(image + dos->e_lfanew);
    if (pe->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR32_MAGIC ||
        pe->OptionalHeader.SizeOfImage < BM_APP_OBJECT + 4 ||
        pe->FileHeader.TimeDateStamp != BM_GAME_RVA(0x6b01d5e1, 0x6b0775bf, 0x6b2c6ab9, 0x6b2e00d5))
        return false;

    if (memcmp(image + LOCAL_DEVICE + 0x90 + 0x18, "\x8b\x30\x39\x7e\x0c\x74\x10", 7) ||
        !matches_call(image + PLAYER_LOG, image + GAME_LOG) ||
        memcmp(image + PLAYER_LOG - 3, "\x50\x6a\x08", 3) ||
        !matches_call(image + CAPTURE_CALL, image + CAPTURE) ||
        !matches_call(image + UPLOAD_CALL, image + UPLOAD) ||
        memcmp(image + UPLOAD + 0x848, "\x8b\x40\x10\xff\xd0\x84\xc0", 7))
        return false;
    runtime_log = report;
    game_log = (void *)(image + GAME_LOG);
    capture_native = (void *)(image + CAPTURE);
    upload_native = (void *)(image + UPLOAD);
    upload_thread = image + UPLOAD_THREAD;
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
          route(begin, (uintptr_t)begin_desync, (const uint8_t *)"\x84\xc0", 2);
    ok &= route(image + PLAYER_LOG, (uintptr_t)log_player, NULL, 0);
    ok &= route(image + CAPTURE_CALL, (uintptr_t)capture_report, NULL, 0);
    ok &= route(image + UPLOAD_CALL, (uintptr_t)upload_report, NULL, 0);
    return ok;
}
