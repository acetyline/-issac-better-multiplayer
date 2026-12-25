#include "bm_friends.h"
#include "bm_game_build.h"
#include "bm_goodtrip.h"
#include "bm_modsync.h"
#include "bm_settings.h"
#include "bm_sync_popup.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#define MINIMAP_ID 1978904635ULL
#define GOODTRIP_PLUS_ID 3813175350ULL
#define START1 BM_GAME_RVA(0x4f4f97, 0x4f5417, 0x4fbbb7, 0x4fbd67)
#define START2 BM_GAME_RVA(0x4f50b4, 0x4f5534, 0x4fbcd4, 0x4fbe84)
#define START_NATIVE BM_GAME_RVA(0x4f8850, 0x4f8cd0, 0x4ff470, 0x4ff620)
enum {
    MAX_MANIFEST = BM_MODSYNC_MAX_PACKET - 8, MAX_ITEMS = 256,
    SUBSCRIBED = 1, INSTALLED = 4, NEEDS_UPDATE = 8, DOWNLOADING = 16, PENDING = 32,
    SYNC_TIMEOUT = 600000, PREVIEW_PAGE_SIZE = 2, PREVIEW_LABEL_SIZE = 64
};

static WCHAR folder[1024];
static void *ugc;
static uint64_t (__cdecl *subscribe_item)(void *, uint64_t);
static uint32_t (__cdecl *item_state)(void *, uint64_t);
static bool (__cdecl *item_path)(void *, uint64_t, uint64_t *, char *, uint32_t, uint32_t *);
static bool (*ready_callback)(void);
static BmModSyncSend send_sync;
static void (__thiscall *native_start)(void *);

static uint64_t room_id, room_owner, local_user, next_poll, deadline, rejoin_room, rejoin_host, rejoin_delay;
static bool ready, failed, sent_scan, apply_requested;
static char scan_request[64];
static bool preview_ready, apply_approved, plan_requested, checking, map_restarted;
static uint64_t applied_room, applied_owner, sources[MAX_ITEMS];
static size_t source_count;
static const char *local_prompt;
static unsigned preview_count, preview_page;
static char preview_labels[MAX_ITEMS][PREVIEW_LABEL_SIZE], preview_title[64];
static uint64_t requested[MAX_ITEMS];
static size_t request_count;
static char host_data[MAX_MANIFEST + 1], local_data[MAX_MANIFEST + 1], installed_data[MAX_MANIFEST + 1];
static char applied_data[MAX_MANIFEST + 1];
static HWND status_window;
static WCHAR old_title[256];

static void status(const WCHAR *title)
{
    if (title && !status_window) {
        HWND candidate = GetActiveWindow();
        if (candidate) {
            GetWindowTextW(candidate, old_title, 256);
            status_window = candidate;
        }
    }
    if (status_window)
        SetWindowTextW(status_window, title ? title : old_title);
    if (!title)
        status_window = NULL;
}

static void __thiscall start_if_synced(void *menu)
{
    if (ready_callback()) {
        status(NULL);
        native_start(menu);
    } else if (!failed)
        status(L"Better Multiplayer – 等待房间成员同步 Mod");
}

static bool call_matches(const uint8_t *image, uint32_t site, uint32_t target)
{
    int32_t distance;
    memcpy(&distance, image + site + 1, sizeof(distance));
    return image[site] == 0xe8 && distance == (int32_t)(target - site - 5);
}

static void redirect_call(uint8_t *site, uintptr_t target)
{
    const uint32_t distance = (uint32_t)(target - ((uintptr_t)site + 5));
    memcpy(site + 1, &distance, sizeof(distance));
}

static bool install_start_gate(void)
{
    if (native_start)
        return true;
    uint8_t *image = (uint8_t *)GetModuleHandleW(NULL);
    const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)image;
    const IMAGE_NT_HEADERS32 *pe = (const IMAGE_NT_HEADERS32 *)(image + dos->e_lfanew);
    if (pe->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR32_MAGIC ||
        pe->OptionalHeader.SizeOfImage < START_NATIVE + 5 ||
        !call_matches(image, START1, START_NATIVE) ||
        !call_matches(image, START2, START_NATIVE))
        return false;
    DWORD start_access, discarded;
    uint8_t *start = image + START1;
    const size_t length = START2 - START1 + 5;
    if (!VirtualProtect(start, length, PAGE_EXECUTE_READWRITE, &start_access))
        return false;
    native_start = (void (__thiscall *)(void *))(image + START_NATIVE);

    redirect_call(start, (uintptr_t)start_if_synced);
    redirect_call(image + START2, (uintptr_t)start_if_synced);

    FlushInstructionCache(GetCurrentProcess(), start, length);
    VirtualProtect(start, length, start_access, &discarded);
    return true;
}

static FILE *sync_file(const WCHAR *name, const WCHAR *mode)
{
    WCHAR path[1080];
    if (swprintf(path, 1080, L"%ls\\%ls", folder, name) < 0)
        return NULL;
    return _wfopen(path, mode);
}

static bool write_file(const WCHAR *name, const char *data)
{
    WCHAR path[1080], temporary[1080];
    if (swprintf(path, 1080, L"%ls\\%ls", folder, name) < 0 ||
        swprintf(temporary, 1080, L"%ls\\update.tmp", folder) < 0)
        return false;
    FILE *file = _wfopen(temporary, L"wb");
    if (!file)
        return false;
    bool written = fputs(data, file) >= 0;
    if (fclose(file) == 0 && written && MoveFileExW(temporary, path, MOVEFILE_REPLACE_EXISTING))
        return true;
    DeleteFileW(temporary);
    return false;
}

static bool read_file(const WCHAR *name, char *data, size_t cap)
{
    FILE *file = sync_file(name, L"rb");
    if (!file)
        return false;
    size_t count = fread(data, 1, cap - 1, file);
    bool complete = fgetc(file) == EOF && !ferror(file);
    fclose(file);
    data[count] = 0;
    return complete;
}

static void sync_error(const char *reason, const WCHAR *title)
{
    failed = true;
    write_file(L"error.txt", reason);
    status(title);
}

void bm_modsync_init(HMODULE steam, bool (*start_ready)(void), BmModSyncSend send, bool hooks_ready)
{
    DWORD length = GetEnvironmentVariableW(L"BETTERMULTIPLAYER_MODSYNC", folder, 1024);
    if (!length || length >= 1024) {
        folder[0] = 0;
        return;
    }
    ready_callback = start_ready;
    send_sync = send;
    void *(__cdecl *get_ugc)(void) =
        (__typeof__(get_ugc))(void *)GetProcAddress(steam, "SteamAPI_SteamUGC_v020");
    subscribe_item = (__typeof__(subscribe_item))(void *)GetProcAddress(steam, "SteamAPI_ISteamUGC_SubscribeItem");
    item_state = (__typeof__(item_state))(void *)GetProcAddress(steam, "SteamAPI_ISteamUGC_GetItemState");
    item_path = (__typeof__(item_path))(void *)GetProcAddress(steam, "SteamAPI_ISteamUGC_GetItemInstallInfo");
    ugc = get_ugc ? get_ugc() : NULL;
    ready = failed = false;
    if (!install_start_gate() || !ugc || !subscribe_item || !item_state || !item_path ||
        !hooks_ready || !bm_sync_popup_init()) {
        ugc = NULL;
        sync_error("setup", L"Better Multiplayer – 请重新安装联机组件");
        return;
    }
    char reconnect[64] = { 0 };
    DWORD route_length = GetEnvironmentVariableA("BETTERMULTIPLAYER_MODSYNC_REJOIN", reconnect, sizeof(reconnect));
    if (!route_length || route_length >= sizeof(reconnect))
        return;
    unsigned long long lobby, host;
    if (sscanf(reconnect, "%llu %llu", &lobby, &host) == 2) {
        map_restarted = !lobby && !host;
        applied_room = rejoin_room = lobby;
        applied_owner = rejoin_host = host;
        if (lobby && !read_file(L"applied.txt", applied_data, sizeof(applied_data)))
            applied_data[0] = 0;
        rejoin_delay = GetTickCount64() + 4000;
    }
}

static size_t read_ids(const char *text, uint64_t *ids);
static bool includes(const uint64_t *list, size_t count, uint64_t id);

static void mark_ready(uint64_t room)
{
    if (!bm_goodtrip_ready()) {
        sync_error("goodtrip", L"Better Multiplayer – 请检查快传组件，详见 transport.log");
        return;
    }
    if (!bm_shared_rng_ready()) {
        sync_error("rng", L"Better Multiplayer – 请检查 TimeMachine 版本，详见 transport.log");
        return;
    }
    if (!bm_mod_scripts_ready()) {
        sync_error("scripts", L"Better Multiplayer – 请检查 Mod 脚本，详见 transport.log");
        return;
    }
    uint64_t ids[MAX_ITEMS];
    size_t count = read_ids(local_data + 4, ids);
    if (count > MAX_ITEMS) {
        sync_error("manifest", L"Better Multiplayer – 请检查 Mod 清单");
        return;
    }
    if (includes(ids, count, MINIMAP_ID) && !bm_minimap_ready()) {
        sync_error("minimapi", L"Better Multiplayer – 请重启游戏加载 MiniMAPI，详见 log.txt");
        return;
    }
    if (!bm_friends_mark_synced(room)) {
        sync_error("roster", L"Better Multiplayer – 请检查角色 Mod 加载顺序");
        return;
    }
    ready = true;
    map_restarted = false;
    status(NULL);
}

static bool read_local_profile(uint64_t room)
{
    if (!scan_request[0]) {
        const int enabled = bm_settings_mods_enabled();
        if (enabled < 0)
            return false;
        snprintf(scan_request, sizeof(scan_request), "%llu %d %llu",
                 (unsigned long long)room, enabled, (unsigned long long)GetTickCount64());
    }
    if (!sent_scan)
        sent_scan = write_file(L"scan.txt", scan_request);
    char completed[sizeof(scan_request)];
    if (!sent_scan || !read_file(L"scan-ready.txt", completed, sizeof(completed)))
        return false;
    if (completed[0] == '!' && strcmp(completed + 1, scan_request) == 0)
        sync_error("scan", L"Better Multiplayer – 请检查 Mod 配置后重新进房，详见 transport.log");
    return strcmp(completed, scan_request) == 0 && read_file(L"local.txt", local_data, sizeof(local_data));
}

void bm_modsync_receive(uint64_t peer, const void *data, uint32_t size)
{
    uint64_t room;
    if (!bm_modsync_wants_messages() || size < sizeof(room) || size > BM_MODSYNC_MAX_PACKET || !data)
        return;
    memcpy(&room, data, sizeof(room));
    if (room != room_id)
        return;
    const char *message = (const char *)data + sizeof(room);
    const uint32_t length = size - sizeof(room);
    if (local_user == room_owner && ready && length == 0) {
        uint8_t response[BM_MODSYNC_MAX_PACKET];
        size_t manifest_size = strlen(local_data);
        memcpy(response, &room, sizeof(room));
        memcpy(response + sizeof(room), local_data, manifest_size);
        send_sync(peer, response, (uint32_t)(sizeof(room) + manifest_size));
    } else if (local_user != room_owner && peer == room_owner && !host_data[0] &&
               length > 7 && memcmp(message, "BM2\n", 4) == 0 && !memchr(message, 0, length)) {
        memcpy(host_data, message, length);
        host_data[length] = 0;
    }
}

static size_t read_ids(const char *text, uint64_t *ids)
{
    size_t count = 0;
    while (*text && *text != '\n' && count < MAX_ITEMS) {
        if (*text < '1' || *text > '9')
            return MAX_ITEMS + 1;
        char *end;
        errno = 0;
        uint64_t id = _strtoui64(text, &end, 10);
        if (errno == ERANGE || end - text > 20 || (*end != ',' && *end != '\n') ||
            (*end == ',' && end[1] == '\n'))
            return MAX_ITEMS + 1;
        for (size_t i = 0; i < count; ++i)
            if (ids[i] == id)
                return MAX_ITEMS + 1;
        ids[count++] = id;
        text = *end == ',' ? end + 1 : end;
    }
    return (*text && *text != '\n') ? MAX_ITEMS + 1 : count;
}

static bool includes(const uint64_t *list, size_t count, uint64_t id)
{
    for (size_t i = 0; i < count; ++i)
        if (list[i] == id)
            return true;
    return false;
}

static bool installed_locally(uint64_t id)
{
    char token[24];
    snprintf(token, sizeof(token), "%llu", (unsigned long long)id);
    const size_t size = strlen(token);
    const char *position = installed_data;
    while ((position = strstr(position, token)) != NULL) {
        if ((position == installed_data || position[-1] == ',') && (position[size] == 0 || position[size] == ','))
            return true;
        position += size;
    }
    return false;
}

static bool workshop_pending(uint32_t state)
{
    return !(state & SUBSCRIBED) || !(state & INSTALLED) || (state & (NEEDS_UPDATE | DOWNLOADING | PENDING));
}

static bool prepare_preview(const uint64_t *ids, size_t count)
{
    const char *names = strchr(host_data + 4, '\n');
    if (!names)
        return false;
    ++names;
    const char *end = strchr(names, '\n');
    if (!end || (count == 0 && names != end))
        return false;

    preview_count = 0;
    for (size_t i = 0; i < count; ++i) {
        const char *next = memchr(names, '\t', (size_t)(end - names));
        if (!next)
            next = end;
        const size_t length = (size_t)(next - names);
        if (!length || length > 400 || (next == end) != (i == count - 1) ||
            !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, names, (int)length, NULL, 0))
            return false;
        for (size_t j = 0; j < length; ++j)
            if ((unsigned char)names[j] < 32 || names[j] == 127)
                return false;

        if (includes(sources, source_count, ids[i]) && workshop_pending(item_state(ugc, ids[i]))) {
            size_t shown = length < 32 ? length : 32;
            while (shown < length && ((unsigned char)names[shown] & 0xc0) == 0x80)
                --shown;
            snprintf(preview_labels[preview_count], PREVIEW_LABEL_SIZE, "[%llu] %.*s%s",
                     (unsigned long long)ids[i], (int)shown, names, shown < length ? "..." : "");
            ++preview_count;
        }
        names = next == end ? end : next + 1;
    }
    return true;
}

static bool confirm_apply(bool repair_map)
{
    if (apply_approved)
        return true;
    const BmSyncPopupChoice choice = bm_sync_popup_choice();
    if (choice == BM_SYNC_POPUP_WAITING)
        return false;
    if (choice == BM_SYNC_POPUP_CANCEL) {
        failed = true;
        status(L"Better Multiplayer – 已取消同步，可离开房间后重试");
        return false;
    }

    const unsigned pages = preview_count ? (preview_count + PREVIEW_PAGE_SIZE - 1) / PREVIEW_PAGE_SIZE : 1;
    if (choice == BM_SYNC_POPUP_CONTINUE) {
        bm_sync_popup_dismiss();
        deadline = GetTickCount64() + SYNC_TIMEOUT;
        if (++preview_page >= pages) {
            apply_approved = true;
            return true;
        }
    }

    const char *lines[PREVIEW_PAGE_SIZE];
    unsigned count = 0;
    const char *title = local_prompt;
    if (repair_map) {
        title = installed_locally(MINIMAP_ID) ? "Enable MiniMAPI and restart?" : "Install MiniMAPI and restart?";
    } else if (preview_count) {
        snprintf(preview_title, sizeof(preview_title), preview_page + 1 < pages ?
                 "Downloads (%u/%u) - next?" : "Download and restart (%u/%u)?", preview_page + 1, pages);
        title = preview_title;
        for (unsigned start = preview_page * PREVIEW_PAGE_SIZE;
             count < PREVIEW_PAGE_SIZE && start + count < preview_count; ++count)
            lines[count] = preview_labels[start + count];
    }
    if (!title || !bm_sync_popup_show(title, lines, count))
        sync_error("popup", L"Better Multiplayer – 请检查同步窗口后重新进房");
    return false;
}

static void prepare_host(uint64_t room)
{
    uint64_t ids[MAX_ITEMS];
    size_t count = read_ids(local_data + 4, ids);
    if (count > MAX_ITEMS) {
        sync_error("manifest", L"Better Multiplayer – 请检查房主 Mod 清单");
        return;
    }
    const bool enabled = includes(ids, count, MINIMAP_ID);
    if (!enabled && !includes(ids, count, GOODTRIP_PLUS_ID)) {
        mark_ready(room);
        return;
    }
    if (!read_file(L"installed.txt", installed_data, sizeof(installed_data)))
        return;
    const bool present = installed_locally(MINIMAP_ID);
    if (enabled && present) {
        mark_ready(room);
        return;
    }
    if (map_restarted) {
        sync_error("minimapi", L"Better Multiplayer – 请检查 MiniMAPI 的安装和启用状态");
        return;
    }
    if (!confirm_apply(true))
        return;

    char item[4160] = {0};
    if (!present) {
        uint32_t state = item_state(ugc, MINIMAP_ID);
        if (!(state & SUBSCRIBED) && !request_count && subscribe_item(ugc, MINIMAP_ID))
            requested[request_count++] = MINIMAP_ID;
        if (workshop_pending(state)) {
            status(L"Better Multiplayer – Steam 正在准备 MiniMAPI");
            return;
        }
        uint64_t length;
        uint32_t stamp;
        char path[4096];
        if (!item_path(ugc, MINIMAP_ID, &length, path, sizeof(path), &stamp))
            return;
        snprintf(item, sizeof(item), "1978904635\t%s\n", path);
    }
    checking = write_file(L"items.txt", item) && write_file(L"host.txt", "MiniMAPI") &&
               write_file(L"check.txt", scan_request);
}

// Workshop labels can differ across languages. The final line holds the profile.
static bool same_profile(const char *a, const char *b)
{
    const char *left = strrchr(a, '\n');
    const char *right = strrchr(b, '\n');
    return left && right && left[1] && strcmp(left, right) == 0;
}

static bool read_guest_plan(uint64_t room, uint64_t owner)
{
    if (!plan_requested) {
        plan_requested = write_file(L"host.txt", host_data) && write_file(L"plan.txt", scan_request);
        return false;
    }
    char plan[128 + MAX_ITEMS * 21];
    if (!read_file(L"plan-ready.txt", plan, sizeof(plan)))
        return false;
    if (plan[0] == '!' && strcmp(plan + 1, scan_request) == 0) {
        sync_error("plan", L"Better Multiplayer – 请核对本地 Mod 和版本，详见 transport.log");
        return false;
    }
    const size_t length = strlen(scan_request);
    if (strncmp(plan, scan_request, length) || plan[length] != '\n')
        return false;
    char *reason = plan + length + 1;
    char *ids = strchr(reason, '\n');
    if (!ids)
        return false;
    *ids++ = 0;
    source_count = read_ids(ids, sources);
    uint64_t required[MAX_ITEMS];
    size_t count = read_ids(host_data + 4, required);
    if (source_count > count || count > MAX_ITEMS)
        goto invalid;
    for (size_t i = 0; i < source_count; ++i)
        if (!includes(required, count, sources[i]))
            goto invalid;
    if (!strcmp(reason, "ready") && !source_count) {
        mark_ready(room);
        return false;
    }
    if (room == applied_room && owner == applied_owner &&
        (!applied_data[0] || same_profile(applied_data, host_data))) {
        sync_error("rejoin", L"Better Multiplayer – 重启后配置仍有差异，详见 transport.log");
        return false;
    }
    if (!strcmp(reason, "install") && source_count)
        local_prompt = "Apply cached mods and restart?";
    else if (!strcmp(reason, "list"))
        local_prompt = "Sync mod list and restart?";
    else if (!strcmp(reason, "settings"))
        local_prompt = "Sync settings and restart?";
    else if (!strcmp(reason, "enable"))
        local_prompt = "Enable mods and restart?";
    else if (!strcmp(reason, "disable"))
        local_prompt = "Disable mods and restart?";
    else
        goto invalid;

    if (prepare_preview(required, count))
        return true;
invalid:
    sync_error("manifest", L"Better Multiplayer – 请房主检查 Mod 清单后重新建房");
    return false;
}

static void prepare_guest(uint64_t room, uint64_t owner)
{
    if (!host_data[0]) {
        send_sync(owner, &room, sizeof(room));
        return;
    }
    if (same_profile(local_data, host_data)) {
        bm_sync_popup_dismiss();
        mark_ready(room);
        return;
    }
    if (!preview_ready && !read_guest_plan(room, owner))
        return;
    preview_ready = true;
    if (!confirm_apply(false))
        return;

    bool waiting = false;
    for (size_t i = 0; i < source_count; ++i) {
        uint64_t id = sources[i];
        uint32_t state = item_state(ugc, id);
        if (!(state & SUBSCRIBED) && !includes(requested, request_count, id) &&
            request_count < MAX_ITEMS && subscribe_item(ugc, id))
            requested[request_count++] = id;
        if (workshop_pending(state))
            waiting = true;
    }
    if (waiting) {
        status(L"Better Multiplayer – Steam 正在准备房主的 Mod");
        return;
    }
    FILE *items = sync_file(L"items.txt", L"wb");
    if (!items)
        return;
    bool complete = true;
    for (size_t i = 0; i < source_count; ++i) {
        uint64_t length;
        uint32_t stamp;
        char path[4096];
        if (item_path(ugc, sources[i], &length, path, sizeof(path), &stamp))
            complete &= fprintf(items, "%llu\t%s\n", (unsigned long long)sources[i], path) > 0;
        else
            complete = false;
    }
    if (fclose(items) != 0 || !complete)
        return;
    checking = write_file(L"check.txt", scan_request);
}

static void finish_check(uint64_t room, uint64_t owner)
{
    char response[sizeof(scan_request) + 1];
    if (!read_file(L"check-ready.txt", response, sizeof(response)))
        return;
    if (response[0] == '!' && !strcmp(response + 1, scan_request)) {
        sync_error("check", L"Better Multiplayer – 请核对工坊版本和本地配置，详见 transport.log");
        return;
    }
    if (strcmp(response, scan_request))
        return;

    char route[48] = "0 0";
    if (owner != local_user)
        snprintf(route, sizeof(route), "%llu %llu", (unsigned long long)room, (unsigned long long)owner);
    status(L"Better Multiplayer – 正在应用 Mod");
    apply_requested = write_file(L"apply.txt", route);
}

void bm_modsync_tick(uint64_t room, uint64_t local, uint64_t owner)
{
    if (!folder[0] || !ugc)
        return;
    const uint64_t now = GetTickCount64();
    if (room_id != room || room_owner != owner) {
        bm_sync_popup_dismiss();
        if (failed)
            write_file(L"error.txt", "");
        // Steam can briefly report an empty lobby while membership refreshes.
        if (room && owner)
            rejoin_room = 0;
        room_id = room;
        room_owner = owner;
        local_user = local;
        host_data[0] = 0;
        scan_request[0] = 0;
        ready = failed = sent_scan = apply_requested = false;
        preview_ready = apply_approved = plan_requested = checking = false;
        source_count = 0;
        local_prompt = NULL;
        preview_page = preview_count = 0;
        next_poll = 0;
        deadline = now + SYNC_TIMEOUT;
        request_count = 0;
        status(NULL);
    }
    if (!room || !owner || now < next_poll || failed || apply_requested || ready)
        return;
    next_poll = now + 1000;
    if (bm_sync_popup_choice() == BM_SYNC_POPUP_WAITING)
        deadline = now + SYNC_TIMEOUT;
    if (now >= deadline) {
        sync_error("timeout", L"Better Multiplayer – 同步超时，请检查工坊下载后重新进房");
        return;
    }
    if (checking) {
        finish_check(room, owner);
        return;
    }
    if (!read_local_profile(room))
        return;
    if (local == owner)
        prepare_host(room);
    else
        prepare_guest(room, owner);
}

bool bm_modsync_wants_messages(void)
{
    return ugc && room_id && !failed && !apply_requested &&
           (local_user == room_owner || (!ready && !host_data[0]));
}

bool bm_modsync_local_ready(void)
{
    return !folder[0] || ready;
}

uint64_t bm_modsync_rejoin(uint64_t room, uint64_t *host)
{
    if (!rejoin_room || room || GetTickCount64() < rejoin_delay)
        return 0;
    rejoin_delay = GetTickCount64() + 1000;
    if (!bm_friends_recovery_room(rejoin_room, rejoin_host))
        return 0;
    uint64_t lobby = rejoin_room;
    rejoin_room = 0;
    *host = rejoin_host;
    return lobby;
}
