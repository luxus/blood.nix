#include "zed.h"
#include <zlib.h>
#ifdef __APPLE__
#include <CoreFoundation/CoreFoundation.h>
#endif

uint32_t zed_crc(uint32_t n) {
#ifdef __APPLE__
    CFAbsoluteTimeGetCurrent();
#endif
    return (uint32_t)crc32(ZED_SEED, (const Bytef *)&n, sizeof n);
}
