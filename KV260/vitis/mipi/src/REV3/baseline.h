#ifndef REV3_BASELINE_H
#define REV3_BASELINE_H
#include <stdint.h>
/* One frozen raw frame in raster order. Every output beat contains its input
 * camera word in bits 29:0 and the corresponding RGB8 baseline in 55:32. */
void rev3_make_pairs(const uint32_t *raw, uint64_t *pairs, void (*service)(void));
#endif
