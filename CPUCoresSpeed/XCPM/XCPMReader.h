#ifndef XCPMReader_h
#define XCPMReader_h

#include <stdbool.h>
#include <stdint.h>

#define XCPM_READER_MAX_CORES 128

typedef struct {
    int core_id;
    double frequency_mhz;
    double utilization;
} XCPMCoreSample;

typedef struct {
    int core_count;
    double package_frequency_mhz;
    double base_frequency_mhz;
    double max_turbo_mhz;
    char cpu_brand[128];
    XCPMCoreSample cores[XCPM_READER_MAX_CORES];
} XCPMSnapshot;

bool xcpm_is_intel_mac(void);
bool xcpm_can_access(void);
int xcpm_read_snapshot(XCPMSnapshot *out);
void xcpm_print_frequency_debug(void);
void xcpm_print_snapshot_debug(const XCPMSnapshot *snapshot, int result);
void xcpm_load_pstate_table_from_iokit(uint32_t *frequencies, int *count, int max_count);
const char *xcpm_snapshot_cpu_brand(const XCPMSnapshot *snapshot);
XCPMCoreSample xcpm_snapshot_core(const XCPMSnapshot *snapshot, int index);

#endif