/* Minimal libsystemd.so.0 for Void (runit): only the three functions Easy Anti-Cheat uses.
 * Same behaviour as systemd's sd_listen_fds, sd_is_socket_unix and sd_notify. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

int sd_listen_fds(int unset_environment) {
    const char *pid = getenv("LISTEN_PID"), *fds = getenv("LISTEN_FDS");
    int n = 0;
    if (pid && fds && strtol(pid, NULL, 10) == getpid()) {
        n = atoi(fds);
        for (int fd = 3; fd < 3 + n; fd++)
            fcntl(fd, F_SETFD, FD_CLOEXEC);
    }
    if (unset_environment) {
        unsetenv("LISTEN_PID");
        unsetenv("LISTEN_FDS");
        unsetenv("LISTEN_FDNAMES");
    }
    return n;
}

int sd_is_socket_unix(int fd, int type, int listening, const char *path, size_t length) {
    struct stat st;
    int value;
    socklen_t len = sizeof value;
    if (fstat(fd, &st) < 0) return -errno;
    if (!S_ISSOCK(st.st_mode)) return 0;
    if (type != 0) {
        if (getsockopt(fd, SOL_SOCKET, SO_TYPE, &value, &len) < 0) return -errno;
        if (value != type) return 0;
    }
    if (listening >= 0) {
        len = sizeof value;
        if (getsockopt(fd, SOL_SOCKET, SO_ACCEPTCONN, &value, &len) < 0) return -errno;
        if (!value != !listening) return 0;
    }
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof addr);
    len = sizeof addr;
    if (getsockname(fd, (struct sockaddr *)&addr, &len) < 0) return -errno;
    if (addr.sun_family != AF_UNIX) return 0;
    if (path) {
        size_t got = len - offsetof(struct sockaddr_un, sun_path);
        if (path[0]) {                      /* file system socket */
            if (strncmp(addr.sun_path, path, sizeof addr.sun_path) != 0) return 0;
        } else {                            /* abstract socket: compare the bytes */
            if (length == 0 || got != length || memcmp(addr.sun_path, path, length) != 0) return 0;
        }
    }
    return 1;
}

int sd_notify(int unset_environment, const char *state) {
    const char *target = getenv("NOTIFY_SOCKET");
    int r = 0;
    if (target && state && (target[0] == '/' || target[0] == '@')) {
        struct sockaddr_un addr = {.sun_family = AF_UNIX};
        size_t n = strlen(target);
        if (n < sizeof addr.sun_path) {
            memcpy(addr.sun_path, target, n);
            if (addr.sun_path[0] == '@') addr.sun_path[0] = 0;
            int s = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
            if (s >= 0) {
                if (sendto(s, state, strlen(state), MSG_NOSIGNAL, (struct sockaddr *)&addr,
                           offsetof(struct sockaddr_un, sun_path) + n) >= 0) r = 1;
                close(s);
            }
        }
    }
    if (unset_environment) unsetenv("NOTIFY_SOCKET");
    return r;   /* 0 = no service manager listening, which is fine under runit */
}
