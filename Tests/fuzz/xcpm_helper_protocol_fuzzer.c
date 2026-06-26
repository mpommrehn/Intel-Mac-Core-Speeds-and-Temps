#include "XCPM/XCPMHelper.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    if (size == 0 || size > 4096) {
        return 0;
    }

    int fds[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) != 0) {
        return 0;
    }

    size_t write_len = size;
    if (write_len > 64) {
        write_len = 64;
    }

    if (write(fds[1], data, write_len) < 0) {
        close(fds[0]);
        close(fds[1]);
        return 0;
    }
    close(fds[1]);

    int should_shutdown = 0;
    (void)xcpm_helper_handle_client(fds[0], getuid(), &should_shutdown);
    close(fds[0]);
    return 0;
}