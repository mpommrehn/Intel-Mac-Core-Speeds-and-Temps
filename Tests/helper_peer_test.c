#include "XCPM/XCPMHelper.h"

#include <assert.h>
#include <errno.h>
#include <stdio.h>
#include <sys/socket.h>
#include <unistd.h>

int main(void) {
    int fds[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) != 0) {
        perror("socketpair");
        return 1;
    }

    uid_t uid = getuid();
    assert(xcpm_helper_verify_peer(fds[0], uid) == 0);

    uid_t wrong = uid > 0 ? uid - 1 : uid + 1;
    int status = xcpm_helper_verify_peer(fds[0], wrong);
    assert(status == EPERM);

    close(fds[0]);
    close(fds[1]);

    printf("helper_peer_test: ok\n");
    return 0;
}