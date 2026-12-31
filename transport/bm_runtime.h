#pragma once
#include <stdbool.h>
#include <stdint.h>

bool bm_runtime_install(void (*report)(const char *));
bool bm_runtime_local_controller(uint32_t *controller);
