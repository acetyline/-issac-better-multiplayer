#ifndef BETTERMULTIPLAYER_GOODTRIP_H
#define BETTERMULTIPLAYER_GOODTRIP_H

#include <stdbool.h>
#include <stdint.h>

bool bm_goodtrip_install(int (*room_role)(void), uint64_t (*room_owner)(void), void (*reporter)(const char *));
bool bm_goodtrip_ready(void);
bool bm_shared_rng_ready(void);
void bm_goodtrip_reset(void);
void bm_goodtrip_set_console_sender(bool (*sender)(uint32_t exec_frame, const char *cmd, uint32_t length));
void bm_goodtrip_receive_console(uint32_t exec_frame, const char *cmd, uint32_t length);

#endif
