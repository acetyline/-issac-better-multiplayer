#ifndef BM_GAME_BUILD_H
#define BM_GAME_BUILD_H

#include <stdint.h>
#include <stdbool.h>
#include <string.h>

typedef enum { BM_J511, BM_J514, BM_J522, BM_J527, BM_RGON_J273, BM_BUILD_COUNT } BmGameBuild;
extern BmGameBuild bm_game_build;

#define BM_GAME_RVA(j511, j514, j522, j527) \
    (bm_game_build == BM_J527 ? (j527) : bm_game_build == BM_J522 ? (j522) : \
     bm_game_build == BM_J514 ? (j514) : (j511))
#define BM_SINCE_522(earlier, current) (bm_game_build >= BM_J522 ? (current) : (earlier))
#define BM_APP_OBJECT BM_GAME_RVA(0x89a094, 0x89b194, 0x8a4294, 0x8a41dc)
#define BM_GAME_OBJECT BM_GAME_RVA(0x8994f8, 0x89a5f8, 0x8a36f8, 0x8a3638)
#define BM_NET_MANAGER BM_SINCE_522(0x4b6a8, 0x4b6b0)
#define BM_NET_FRAME (BM_NET_MANAGER + 0xc)
#define BM_NET_ACTIVE (BM_NET_MANAGER + 0x28)
#define BM_NET_TRANSITION BM_SINCE_522(0x4b400, 0x4b408)

static inline bool bm_game_call(const uint8_t *image, uint32_t site, uint32_t target)
{
    uint32_t delta;
    memcpy(&delta, image + site + 1, sizeof(delta));
    return image[site] == 0xe8 && delta == target - site - 5;
}

#endif
