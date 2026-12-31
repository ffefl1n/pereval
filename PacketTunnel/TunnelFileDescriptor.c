#include <stdint.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/ioctl.h>
#include <sys/kern_control.h>

/// Finds the utun kernel-control socket owned by NEPacketTunnelProvider.
///
/// On iOS 16+ `packetFlow.value(forKeyPath: "socket.fileDescriptor")` can return nil.
/// This is the WireGuard fallback: scan open descriptors for an AF_SYSTEM socket whose
/// kernel-control id matches `com.apple.net.utun_control`.
///
/// Returns the file descriptor, or -1 when none is found.
int32_t pereval_find_utun_fd(void) {
    struct ctl_info info;
    memset(&info, 0, sizeof(info));
    strncpy(info.ctl_name, "com.apple.net.utun_control", sizeof(info.ctl_name) - 1);

    for (int fd = 0; fd <= 1024; fd++) {
        struct sockaddr_ctl addr;
        socklen_t length = sizeof(addr);
        if (getpeername(fd, (struct sockaddr *)&addr, &length) != 0) {
            continue;
        }
        if (addr.sc_family != AF_SYSTEM) {
            continue;
        }
        if (info.ctl_id == 0) {
            if (ioctl(fd, CTLIOCGINFO, &info) != 0) {
                continue;
            }
        }
        if (addr.sc_id == info.ctl_id) {
            return fd;
        }
    }
    return -1;
}
