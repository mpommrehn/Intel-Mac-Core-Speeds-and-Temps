#include "XCPM/XCPMHelper.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static const char *install_log_path = "/tmp/CPUCoresSpeed-helper.log";

static uid_t parse_uid_arg(int argc, char **argv) {
    uid_t client_uid = getuid();
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--uid") == 0 && i + 1 < argc) {
            client_uid = (uid_t)strtoul(argv[i + 1], NULL, 10);
            break;
        }
    }
    return client_uid;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: CPUCoresSpeedHelper --launch-daemon --uid <uid>\n");
        return 1;
    }

    uid_t client_uid = parse_uid_arg(argc, argv);

    if (strcmp(argv[1], "--launch-daemon") == 0) {
        if (geteuid() != 0) {
            fprintf(stderr, "CPUCoresSpeedHelper --launch-daemon requires root access to /dev/xcpm\n");
            return EPERM;
        }
        return xcpm_helper_launch(client_uid, install_log_path);
    }

    if (strcmp(argv[1], "--serve-daemon") == 0) {
        if (geteuid() != 0) {
            fprintf(stderr, "CPUCoresSpeedHelper --serve-daemon requires root access to /dev/xcpm\n");
            return EPERM;
        }
        return xcpm_helper_serve(client_uid);
    }

    fprintf(stderr, "usage: CPUCoresSpeedHelper --launch-daemon --uid <uid>\n");
    return 1;
}