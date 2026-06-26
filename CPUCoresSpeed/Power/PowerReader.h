#ifndef PowerReader_h
#define PowerReader_h

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    bool valid;
    bool on_ac;
    double system_power_w;
    double wall_estimate_w;
    double adapter_loss_w;
    double current_a;
    double voltage_v;
    double adapter_watts_max;
} SystemPowerSnapshot;

typedef struct {
    bool valid;
    double package_power_w;
    double cpu_power_w;
    double gt_power_w;
    double dram_power_w;
    double gpu_sampler_power_w;
    uint64_t sampled_at_ms;
    char active_limits[96];
} PackagePowerSnapshot;

bool system_power_read(SystemPowerSnapshot *out);
bool package_power_read_cached(PackagePowerSnapshot *out);
void package_power_poll_start(void);
void package_power_poll_stop(void);

#endif