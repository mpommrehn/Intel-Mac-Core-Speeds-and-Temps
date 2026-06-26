#include "XCPM/XCPMReader.h"
#include "Power/PowerReader.h"

#include <errno.h>
#include <string.h>

int xcpm_read_snapshot(XCPMSnapshot *out) {
    if (!out) {
        return EINVAL;
    }
    memset(out, 0, sizeof(*out));
    out->core_count = 4;
    out->base_frequency_mhz = 2400.0;
    out->package_frequency_mhz = 1800.0;
    out->max_turbo_mhz = 5000.0;
    strncpy(out->cpu_brand, "Fuzz Intel CPU", sizeof(out->cpu_brand) - 1);
    return 0;
}

bool package_power_read_cached(PackagePowerSnapshot *out) {
    if (!out) {
        return false;
    }
    memset(out, 0, sizeof(*out));
    return false;
}

void package_power_poll_start(void) {}
void package_power_poll_stop(void) {}