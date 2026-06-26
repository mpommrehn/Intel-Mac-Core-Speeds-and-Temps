#include "XCPMHelper.h"
#include "Power/PowerReader.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#define XCPM_HELPER_MAGIC 0x5843504Du /* XCPM */
#define XCPM_HELPER_REQ_SNAPSHOT 0x58435053u /* XCPS */
#define XCPM_HELPER_REQ_SHUTDOWN 0x58435058u /* XCPX */

typedef struct __attribute__((packed)) {
    uint32_t magic;
    int32_t result;
    XCPMSnapshot snapshot;
    PackagePowerSnapshot package_power;
} xcpm_helper_response_t;

bool xcpm_helper_socket_path(uid_t client_uid, char *out, size_t out_len) {
    if (!out || out_len == 0) {
        return false;
    }
    int written = snprintf(out, out_len, "/tmp/CPUCoresSpeed.%u.sock", client_uid);
    return written > 0 && (size_t)written < out_len;
}

bool xcpm_helper_pid_path(uid_t client_uid, char *out, size_t out_len) {
    if (!out || out_len == 0) {
        return false;
    }
    int written = snprintf(out, out_len, "/tmp/CPUCoresSpeed.%u.pid", client_uid);
    return written > 0 && (size_t)written < out_len;
}

void xcpm_helper_stop_existing(uid_t client_uid) {
    char pid_path[108];
    if (xcpm_helper_pid_path(client_uid, pid_path, sizeof(pid_path))) {
        FILE *pid_file = fopen(pid_path, "r");
        if (pid_file) {
            pid_t existing_pid = 0;
            if (fscanf(pid_file, "%d", &existing_pid) == 1 && existing_pid > 1) {
                kill(existing_pid, SIGTERM);
                for (int i = 0; i < 20; i++) {
                    if (kill(existing_pid, 0) != 0) {
                        break;
                    }
                    usleep(50000);
                }
                kill(existing_pid, SIGKILL);
            }
            fclose(pid_file);
        }
        unlink(pid_path);
    }

    char socket_path[108];
    if (xcpm_helper_socket_path(client_uid, socket_path, sizeof(socket_path))) {
        unlink(socket_path);
    }
}

static void xcpm_helper_daemonize(const char *log_path) {
    pid_t pid = fork();
    if (pid < 0) {
        _exit(1);
    }
    if (pid > 0) {
        _exit(0);
    }

    if (setsid() < 0) {
        _exit(1);
    }

    pid = fork();
    if (pid < 0) {
        _exit(1);
    }
    if (pid > 0) {
        _exit(0);
    }

    chdir("/");

    int null_fd = open("/dev/null", O_RDWR);
    if (null_fd >= 0) {
        dup2(null_fd, STDIN_FILENO);
        if (!log_path) {
            dup2(null_fd, STDOUT_FILENO);
            dup2(null_fd, STDERR_FILENO);
        }
        if (null_fd > STDERR_FILENO) {
            close(null_fd);
        }
    }

    if (log_path) {
        int log_fd = open(log_path, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (log_fd >= 0) {
            dup2(log_fd, STDOUT_FILENO);
            dup2(log_fd, STDERR_FILENO);
            if (log_fd > STDERR_FILENO) {
                close(log_fd);
            }
        }
    }
}

static int xcpm_helper_write_pid_file(uid_t client_uid) {
    char pid_path[108];
    if (!xcpm_helper_pid_path(client_uid, pid_path, sizeof(pid_path))) {
        return EINVAL;
    }

    FILE *pid_file = fopen(pid_path, "w");
    if (!pid_file) {
        return errno;
    }

    fprintf(pid_file, "%d\n", getpid());
    fclose(pid_file);

    if (chown(pid_path, client_uid, -1) != 0) {
        return errno;
    }
    if (chmod(pid_path, 0644) != 0) {
        return errno;
    }
    return 0;
}

int xcpm_helper_launch(uid_t client_uid, const char *log_path) {
    if (geteuid() != 0) {
        return EPERM;
    }

    xcpm_helper_stop_existing(client_uid);

    pid_t pid = fork();
    if (pid < 0) {
        return errno;
    }

    if (pid > 0) {
        for (int attempt = 0; attempt < 100; attempt++) {
            if (xcpm_helper_is_running(client_uid)) {
                int status = 0;
                waitpid(pid, &status, WNOHANG);
                return 0;
            }
            int status = 0;
            pid_t reaped = waitpid(pid, &status, WNOHANG);
            if (reaped == pid) {
                return xcpm_helper_is_running(client_uid) ? 0 : ETIMEDOUT;
            }
            usleep(100000);
        }
        kill(pid, SIGTERM);
        waitpid(pid, NULL, 0);
        return ETIMEDOUT;
    }

    xcpm_helper_daemonize(log_path);

    int pid_status = xcpm_helper_write_pid_file(client_uid);
    if (pid_status != 0) {
        _exit(pid_status);
    }

    int serve_status = xcpm_helper_serve(client_uid);
    char pid_path[108];
    if (xcpm_helper_pid_path(client_uid, pid_path, sizeof(pid_path))) {
        unlink(pid_path);
    }
    _exit(serve_status != 0 ? 1 : 0);
}

static void xcpm_helper_set_socket_timeouts(int fd, int seconds) {
    struct timeval tv;
    tv.tv_sec = seconds;
    tv.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
}

bool xcpm_helper_is_running(uid_t client_uid) {
    char path[108];
    if (!xcpm_helper_socket_path(client_uid, path, sizeof(path))) {
        return false;
    }

    struct stat st;
    if (stat(path, &st) != 0 || !S_ISSOCK(st.st_mode)) {
        return false;
    }

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
        return false;
    }

    xcpm_helper_set_socket_timeouts(fd, 2);

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, path, sizeof(addr.sun_path) - 1);

    int ok = connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0;
    close(fd);
    return ok;
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    while (len > 0) {
        ssize_t n = write(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        if (n == 0) {
            return -1;
        }
        p += (size_t)n;
        len -= (size_t)n;
    }
    return 0;
}

static int read_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    while (len > 0) {
        ssize_t n = read(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        if (n == 0) {
            return -1;
        }
        p += (size_t)n;
        len -= (size_t)n;
    }
    return 0;
}

int xcpm_helper_verify_peer(int client_fd, uid_t expected_uid) {
    uid_t peer_uid = (uid_t)-1;
    gid_t peer_gid = 0;
    if (getpeereid(client_fd, &peer_uid, &peer_gid) != 0) {
        return errno;
    }
    if (peer_uid != expected_uid) {
        return EPERM;
    }
    return 0;
}

int xcpm_helper_handle_client(int client_fd, uid_t client_uid, int *should_shutdown) {
    if (xcpm_helper_verify_peer(client_fd, client_uid) != 0) {
        return -1;
    }

    uint32_t request = XCPM_HELPER_REQ_SNAPSHOT;
    if (read_all(client_fd, &request, sizeof(request)) != 0) {
        return -1;
    }

    if (request == XCPM_HELPER_REQ_SHUTDOWN) {
        if (should_shutdown) {
            *should_shutdown = 1;
        }
        return 0;
    }

    if (request != XCPM_HELPER_REQ_SNAPSHOT) {
        return -1;
    }

    xcpm_helper_response_t response;
    XCPMSnapshot snapshot;
    memset(&response, 0, sizeof(response));
    memset(&snapshot, 0, sizeof(snapshot));
    response.magic = XCPM_HELPER_MAGIC;
    response.result = xcpm_read_snapshot(&snapshot);
    response.snapshot = snapshot;
    PackagePowerSnapshot package_power;
    memset(&package_power, 0, sizeof(package_power));
    package_power_read_cached(&package_power);
    response.package_power = package_power;

    if (write_all(client_fd, &response, sizeof(response)) != 0) {
        return -1;
    }
    return 0;
}

int xcpm_helper_serve(uid_t client_uid) {
    if (geteuid() != 0) {
        return EPERM;
    }

    package_power_poll_start();
    signal(SIGPIPE, SIG_IGN);

    char path[108];
    if (!xcpm_helper_socket_path(client_uid, path, sizeof(path))) {
        return EINVAL;
    }

    unlink(path);

    int server_fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (server_fd < 0) {
        return errno;
    }

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, path, sizeof(addr.sun_path) - 1);

    if (bind(server_fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        int err = errno;
        close(server_fd);
        return err;
    }

    if (chown(path, client_uid, -1) != 0) {
        int err = errno;
        close(server_fd);
        unlink(path);
        return err;
    }

    if (chmod(path, 0600) != 0) {
        int err = errno;
        close(server_fd);
        unlink(path);
        return err;
    }

    if (listen(server_fd, 8) != 0) {
        int err = errno;
        close(server_fd);
        unlink(path);
        return err;
    }

    for (;;) {
        int client_fd = accept(server_fd, NULL, NULL);
        if (client_fd < 0) {
            if (errno == EINTR) {
                continue;
            }
            close(server_fd);
            unlink(path);
            return errno;
        }

        int should_shutdown = 0;
        xcpm_helper_handle_client(client_fd, client_uid, &should_shutdown);
        close(client_fd);
        if (should_shutdown) {
            close(server_fd);
            unlink(path);
            return 0;
        }
    }
}

int xcpm_helper_fetch_snapshot(uid_t client_uid, XCPMSnapshot *out, int *result_out, PackagePowerSnapshot *power_out) {
    if (!out) {
        return EINVAL;
    }

    char path[108];
    if (!xcpm_helper_socket_path(client_uid, path, sizeof(path))) {
        return EINVAL;
    }

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
        return errno;
    }

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, path, sizeof(addr.sun_path) - 1);

    xcpm_helper_set_socket_timeouts(fd, 5);

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        int err = errno;
        close(fd);
        return err;
    }

    uint32_t request = XCPM_HELPER_REQ_SNAPSHOT;
    if (write_all(fd, &request, sizeof(request)) != 0) {
        close(fd);
        return EIO;
    }

    xcpm_helper_response_t response;
    memset(&response, 0, sizeof(response));
    if (read_all(fd, &response, sizeof(response)) != 0) {
        close(fd);
        return EIO;
    }
    close(fd);

    if (response.magic != XCPM_HELPER_MAGIC) {
        return EPROTO;
    }

    *out = response.snapshot;
    if (result_out) {
        *result_out = response.result;
    }
    if (power_out) {
        *power_out = response.package_power;
    }
    return 0;
}

int xcpm_helper_request_shutdown(uid_t client_uid) {
    char path[108];
    if (!xcpm_helper_socket_path(client_uid, path, sizeof(path))) {
        return EINVAL;
    }

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
        return errno;
    }

    xcpm_helper_set_socket_timeouts(fd, 2);

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, path, sizeof(addr.sun_path) - 1);

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        int err = errno;
        close(fd);
        return err;
    }

    uint32_t request = XCPM_HELPER_REQ_SHUTDOWN;
    if (write_all(fd, &request, sizeof(request)) != 0) {
        close(fd);
        return EIO;
    }

    close(fd);
    return 0;
}