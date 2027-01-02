#pragma once

// Only advertise a bound, live port. During shutdown notifyd can still
// contain the previous PID:port until the daemon finishes closing the socket.
static inline int VisibleTransferPort(int livePort, int stopping) {
    return !stopping && livePort > 0 && livePort <= 65535 ? livePort : 0;
}
