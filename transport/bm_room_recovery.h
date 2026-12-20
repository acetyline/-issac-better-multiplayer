#ifndef BETTERMULTIPLAYER_ROOM_RECOVERY_H
#define BETTERMULTIPLAYER_ROOM_RECOVERY_H

#include <stdbool.h>

bool bm_room_item_copy_install(void);
bool bm_pickup_anim_install(void);
// Return values for host_mode callback:
// 0 = not eligible, 1 = active desync recovery host, 2 = active normal host
bool bm_room_recovery_install(int (*host_mode)(void), void (*report)(const char *));

#endif
