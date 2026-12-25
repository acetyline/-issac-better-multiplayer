#include "../transport/bm_modsync.c"
#include "../transport/bm_sync_popup.c"

#define CHECK(condition) do { \
    if (!(condition)) { fprintf(stderr, "Line %d: %s\n", __LINE__, #condition); exit(1); } \
} while (0)

BmGameBuild bm_game_build = BM_J527;
bool bm_friends_mark_synced(uint64_t room) { return room == 42; }
bool bm_friends_recovery_room(uint64_t room, uint64_t owner) { return room == 42 && owner == 7; }
bool bm_goodtrip_ready(void) { return true; }
bool bm_shared_rng_ready(void) { return true; }
bool bm_mod_scripts_ready(void) { return true; }
bool bm_minimap_ready(void) { return true; }
int bm_settings_mods_enabled(void) { return 1; }

static uint8_t net[0x50000], *app = net;
static PopupEntry rows[16];
static unsigned row_count, subscriptions, shown;
static bool cached;
static const char *title;

static uint32_t __cdecl workshop(void *context, uint64_t id)
{
    CHECK(context == net && (id == MINIMAP_ID || (id >= 10 && id < 14)));
    return cached ? INSTALLED | SUBSCRIBED : 0;
}

static uint64_t __cdecl subscribe(void *context, uint64_t id)
{
    CHECK(!workshop(context, id));
    return ++subscriptions;
}

static bool __cdecl location(void *context, uint64_t id, uint64_t *bytes, char *path, uint32_t cap, uint32_t *stamp)
{
    CHECK(workshop(context, id) && cap > 32);
    *bytes = *stamp = 1;
    snprintf(path, cap, "D:\\workshop\\%llu", (unsigned long long)id);
    return true;
}

static void __thiscall create(void *popup, void *context, PopupHandler fn, void *arg, const Position *center)
{
    CHECK(context == net + POPUP_CONTEXT && fn == choose && arg == (void *)generation && center);
    row_count = 0;
    PopupEntry *start = rows;
    memcpy((uint8_t *)popup + POPUP_ENTRIES, &start, sizeof(start));
}

static void __thiscall line(void *popup, const char *label, const Position *pos, const int *format,
                            const float *color, void *context)
{
    CHECK(popup && label && *label && pos && format && color && !context && row_count < 12);
    rows[row_count++] = (PopupEntry){.text = label, .choice = UINT32_MAX};
}

static void __fastcall question(const char *text, void *popup)
{
    title = text;
    rows[row_count++] = (PopupEntry){.text = text, .choice = UINT32_MAX};
    rows[row_count++] = (PopupEntry){.choice = CONTINUE_CHOICE};
    rows[row_count++] = (PopupEntry){.choice = CANCEL_CHOICE};
    PopupEntry *end = rows + row_count;
    memcpy((uint8_t *)popup + POPUP_ENTRIES + sizeof(end), &end, sizeof(end));
}

static int __thiscall display(void *manager, void *popup)
{
    CHECK(manager == net + POPUP_MANAGER && popup && row_count >= 3);
    CHECK(rows[row_count - 1].choice == CANCEL_CHOICE && rows[row_count - 2].choice == CONTINUE_CHOICE);
    CHECK(rows[row_count - 3].text == title);
    ++shown;
    return 1;
}

static void __thiscall close_test(void *manager, const int *id, const uint32_t *choice)
{
    CHECK(manager == net + POPUP_MANAGER && *id == 1 && *choice == CANCEL_CHOICE);
}

static void __thiscall release(void *popup) { CHECK(popup); }

static void begin(bool host)
{
    bm_modsync_tick(0, 9, 0);
    bm_modsync_tick(42, host ? 7 : 9, 7);
    strcpy(scan_request, "42 1 123");
    strcpy(local_data, "BM2\n10\nMod\none");
    strcpy(host_data, "BM2\n10,11,12,13\nMod\tNew\tMore\tLast\ntwo");
    plan_requested = true;
    shown = subscriptions = 0;
    cached = false;
}

static void plan(const char *reason)
{
    char data[256];
    snprintf(data, sizeof(data), "%s\n%s\n", scan_request, reason);
    CHECK(write_file(L"plan-ready.txt", data));
    prepare_guest(42, 7);
}

static void answer(uint32_t input)
{
    CHECK(bm_sync_popup_choice() == BM_SYNC_POPUP_WAITING);
    choose(&input, (void *)generation);
    if (local_user == room_owner) prepare_host(42);
    else prepare_guest(42, 7);
}

int main(void)
{
    WCHAR temp[MAX_PATH];
    CHECK(GetTempPathW(MAX_PATH, temp));
    CHECK(swprintf(folder, 1024, L"%lsbm-popup-%lu-%llu", temp, GetCurrentProcessId(), GetTickCount64()) > 0);
    CHECK(CreateDirectoryW(folder, NULL));
    ugc = net;
    item_state = workshop;
    subscribe_item = subscribe;
    item_path = location;
    net_state = &app;
    construct = create;
    add_text = line;
    confirm = question;
    add_popup = display;
    close_popup = close_test;
    destroy = release;

    begin(false);
    strcpy(host_data, "BM2\n10\nLocalized\none");
    prepare_guest(42, 7);
    CHECK(ready && !shown);
    begin(false);
    plan("ready\n");
    CHECK(ready && !shown);
    begin(false);
    plan("list\n");
    CHECK(row_count == 3 && strstr(title, "list") && !subscriptions);
    answer(CANCEL_CHOICE);
    CHECK(failed && !checking && !apply_requested);
    begin(false);
    plan("settings\n");
    CHECK(row_count == 3 && strstr(title, "settings"));
    answer(CONTINUE_CHOICE);
    CHECK(checking && !apply_requested && !subscriptions);
    CHECK(write_file(L"check-ready.txt", "42 1 122"));
    finish_check(42, 7);
    CHECK(!apply_requested && !failed);
    CHECK(write_file(L"check-ready.txt", "!42 1 123"));
    finish_check(42, 7);
    CHECK(failed && !apply_requested);
    begin(false);
    cached = true;
    plan("install\n12");
    CHECK(row_count == 3 && strstr(title, "cached"));
    answer(CONTINUE_CHOICE);
    CHECK(checking && !subscriptions);
    char buf[256];
    CHECK(read_file(L"items.txt", buf, sizeof(buf)) && !strcmp(buf, "12\tD:\\workshop\\12\n"));
    CHECK(write_file(L"check-ready.txt", scan_request));
    finish_check(42, 7);
    CHECK(apply_requested && read_file(L"apply.txt", buf, sizeof(buf)) && !strcmp(buf, "42 7"));

    begin(false);
    applied_room = 42;
    applied_owner = 7;
    strcpy(applied_data, "BM2\n10,11,12,13\nA\tB\tC\tD\ntwo");
    plan("enable\n");
    CHECK(failed && !shown && !apply_requested);
    for (unsigned attempt = 0; attempt < 3; ++attempt) {
        begin(false);
        plan("settings\n");
        CHECK(failed && !shown && !apply_requested && !checking);
    }
    begin(false);
    strcpy(local_data, applied_data);
    prepare_guest(42, 7);
    CHECK(ready && !shown);
    begin(false);
    plan("settings\n");
    CHECK(failed && !shown && !apply_requested);
    begin(false);
    strcpy(host_data, "BM2\n10,11,12,13\nA\tB\tC\tD\nchanged");
    plan("settings\n");
    CHECK(!failed && shown == 1 && !apply_requested);
    answer(CANCEL_CHOICE);
    begin(false);
    applied_owner = 8;
    plan("settings\n");
    CHECK(!failed && shown == 1 && !apply_requested);
    answer(CANCEL_CHOICE);
    begin(false);
    plan("install\n11,12,13");
    CHECK(row_count == 5 && strstr(title, "1/2") && strstr(rows[0].text, "[11]"));
    answer(CONTINUE_CHOICE);
    CHECK(row_count == 4 && strstr(title, "2/2") && strstr(rows[0].text, "[13]") && !subscriptions);
    answer(CONTINUE_CHOICE);
    CHECK(subscriptions == 3 && !checking);
    prepare_guest(42, 7);
    CHECK(subscriptions == 3 && shown == 2);
    cached = true;
    prepare_guest(42, 7);
    CHECK(checking && shown == 2 && !apply_requested);
    begin(false);
    plan("install\n222");
    CHECK(failed && !shown);
    begin(true);
    strcpy(local_data, "BM2\n3813175350\nGoodTripPlus\nthree");
    CHECK(write_file(L"installed.txt", "1978904635"));
    prepare_host(42);
    CHECK(row_count == 3 && strstr(title, "Enable MiniMAPI"));
    answer(CONTINUE_CHOICE);
    CHECK(checking && !subscriptions);
    finish_check(42, 7);
    CHECK(apply_requested && read_file(L"apply.txt", buf, sizeof(buf)) && !strcmp(buf, "0 0"));
    map_restarted = true;
    begin(true);
    strcpy(local_data, "BM2\n3813175350\nGoodTripPlus\nthree");
    prepare_host(42);
    CHECK(failed && !shown && !apply_requested);
    puts("Sync confirmation, pagination, cancellation, rejoin and preflight passed.");
    return 0;
}
