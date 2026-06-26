#ifndef XCPMHelper_h
#define XCPMHelper_h

#include <stdbool.h>
#include <sys/types.h>

#include "XCPMReader.h"
#include "Power/PowerReader.h"

bool xcpm_helper_socket_path(uid_t client_uid, char *out, size_t out_len);
bool xcpm_helper_pid_path(uid_t client_uid, char *out, size_t out_len);
bool xcpm_helper_is_running(uid_t client_uid);
void xcpm_helper_stop_existing(uid_t client_uid);
int xcpm_helper_launch(uid_t client_uid, const char *log_path);
int xcpm_helper_serve(uid_t client_uid);
int xcpm_helper_fetch_snapshot(uid_t client_uid, XCPMSnapshot *out, int *result_out, PackagePowerSnapshot *power_out);
int xcpm_helper_request_shutdown(uid_t client_uid);
int xcpm_helper_verify_peer(int client_fd, uid_t expected_uid);
int xcpm_helper_handle_client(int client_fd, uid_t client_uid, int *should_shutdown);

#endif