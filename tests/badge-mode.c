#include "../src/native/BadgeMode.h"
#include <assert.h>
#include <string.h>

int main(void) {
    assert(!strcmp(ATBadgeSample(ATBadgeDigits), "8787"));
    assert(!strcmp(ATBadgeSample(ATBadgeOn), "ON"));
    assert(!strcmp(ATBadgeSample(ATBadgeArrows), "\xe2\x87\x85"));
    assert(!ATBadgeSample(ATBadgeAuto) && !ATBadgeSample(ATBadgeLabel));
    for (int mode = 0; mode < ATBadgeCount; ++mode) {
        for (int mask = 0; mask < 8; ++mask) {
            int available = mask & 1, expired = mask & 2, called = mask & 4;
            assert(!ATUseLabel(mode, 0, available, expired, called));
            int label = ATUseLabel(mode, 8787, available, expired, called);
            if (mode == ATBadgeLabel) assert(label);
            else if (mode != ATBadgeAuto) assert(!label);
            else if (!available) assert(label);
            else if (!expired || called) assert(!label);
            else assert(label);
        }
    }
    return 0;
}
