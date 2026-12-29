#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct { const char *name; void *address; } BmSteamImport;
bool bm_repentogon_init(const BmSteamImport *imports, unsigned count);
void bm_repentogon_activate(bool (*can_start)(void), void (*report)(const char *));
void bm_repentogon_room(uint64_t lobby);
bool bm_repentogon_profile_ready(void);
bool bm_repentogon_roster(char *out, size_t capacity);
