#pragma once

#include <stdbool.h>
#include <stdint.h>

bool bm_rgon_guard_register(uint8_t *image, void (*logger)(const char *));
bool bm_rgon_guard_activate(void);
void bm_rgon_guard_room(bool joined);
bool bm_rgon_guard_ready(void);
