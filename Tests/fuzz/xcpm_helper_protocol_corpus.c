#include "XCPM/XCPMHelper.h"

#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

static int replay_payload(const uint8_t *data, size_t size) {
    if (size == 0 || size > 4096) {
        return 0;
    }

    int fds[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) != 0) {
        return 0;
    }

    size_t write_len = size > 64 ? 64 : size;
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

static int replay_file(const char *path) {
    FILE *fp = fopen(path, "rb");
    if (!fp) {
        return 1;
    }

    uint8_t buffer[4096];
    size_t read_len = fread(buffer, 1, sizeof(buffer), fp);
    fclose(fp);
    replay_payload(buffer, read_len);
    return 0;
}

static int replay_directory(const char *dir_path) {
    DIR *dir = opendir(dir_path);
    if (!dir) {
        return 1;
    }

    struct dirent *entry;
    char path[1024];
    while ((entry = readdir(dir)) != NULL) {
        if (entry->d_name[0] == '.') {
            continue;
        }
        snprintf(path, sizeof(path), "%s/%s", dir_path, entry->d_name);
        struct stat st;
        if (stat(path, &st) != 0 || !S_ISREG(st.st_mode)) {
            continue;
        }
        if (replay_file(path) != 0) {
            closedir(dir);
            return 1;
        }
    }

    closedir(dir);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <corpus-dir>\n", argv[0]);
        return 1;
    }

    if (replay_directory(argv[1]) != 0) {
        fprintf(stderr, "corpus replay failed\n");
        return 1;
    }

    printf("helper_protocol_corpus: ok\n");
    return 0;
}