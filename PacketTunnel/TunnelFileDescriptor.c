#include <stdint.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/ioctl.h>

// <sys/kern_control.h> is not shipped in the iOS SDK, so mirror the two
// structures and the ioctl number from the Darwin XNU headers.
#define PEreval_AF_SYSTEM 32
#define PEreval_CTLIOCGINFO 0xc0644e03UL

typedef struct {
    uint32_t ctl_id;
    char ctl_name[96];
} pereval_ctl_info_t;

typedef struct {
    uint8_t sc_len;
    uint8_t sc_family;
    uint16_t ss_sysaddr;
    uint32_t sc_id;
    uint32_t sc_unit;
    uint32_t sc_reserved[5];
} pereval_sockaddr_ctl_t;

/// Finds the utun kernel-control socket owned by NEPacketTunnelProvider.
///
/// On iOS 16+ `packetFlow.value(forKeyPath: "socket.fileDescriptor")` can return nil.
/// This is the WireGuard fallback: scan open descriptors for an AF_SYSTEM socket whose
/// kernel-control id matches `com.apple.net.utun_control`.
///
/// Returns the file descriptor, or -1 when none is found.
int32_t pereval_find_utun_fd(void) {
    pereval_ctl_info_t info;
    memset(&info, 0, sizeof(info));
    strncpy(info.ctl_name, "com.apple.net.utun_control", sizeof(info.ctl_name) - 1);

    for (int fd = 0; fd <= 1024; fd++) {
        pereval_sockaddr_ctl_t addr;
        socklen_t length = sizeof(addr);
        if (getpeername(fd, (struct sockaddr *)&addr, &length) != 0) {
            continue;
        }
        if (addr.sc_family != PEreval_AF_SYSTEM) {
            continue;
        }
        if (info.ctl_id == 0) {
            if (ioctl(fd, PEreval_CTLIOCGINFO, &info) != 0) {
                continue;
            }
        }
        if (addr.sc_id == info.ctl_id) {
            return fd;
        }
    }
    return -1;
}
