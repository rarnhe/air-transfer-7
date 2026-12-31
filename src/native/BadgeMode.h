#pragma once

#define AT_BADGE_CHANNEL "com.local.airtransfer7.badge"
typedef enum {
    ATBadgeAuto, ATBadgeDigits, ATBadgeOn, ATBadgeArrows, ATBadgeLabel, ATBadgeCount
} ATBadgeMode;

static inline const char *ATBadgeSample(ATBadgeMode mode) {
    switch (mode) {
        case ATBadgeDigits: return "8787";
        case ATBadgeOn: return "ON";
        case ATBadgeArrows: return "⇅";
        default: return 0;
    }
}

// Strict test modes never paint a label, even when the OS skips the getter.
static inline int ATUseLabel(ATBadgeMode mode, int port, int nativeAvailable,
                            int graceExpired, int getterCalled) {
    return port > 0 && (mode == ATBadgeLabel ||
        (mode == ATBadgeAuto && (!nativeAvailable || (graceExpired && !getterCalled))));
}
