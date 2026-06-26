#ifndef SMCReader_h
#define SMCReader_h

#include <stdbool.h>
#include <stdint.h>

#define SMC_READER_MAX_PHYSICAL_CORES 16
#define SMC_READER_MAX_FANS 4

typedef struct {
    bool available;
    int physical_core_count;
    double cpu_core_celsius[SMC_READER_MAX_PHYSICAL_CORES];
    bool cpu_core_valid[SMC_READER_MAX_PHYSICAL_CORES];
    double cpu_average_celsius;
    bool cpu_average_valid;
    double cpu_proximity_celsius;
    bool cpu_proximity_valid;
    double cpu_max_celsius;
    bool cpu_max_valid;
    double gpu_discrete_celsius;
    bool gpu_discrete_valid;
    char gpu_discrete_name[64];
    double gpu_proximity_celsius;
    bool gpu_proximity_valid;
    int fan_count;
    double fan_rpm[SMC_READER_MAX_FANS];
    double fan_max_rpm[SMC_READER_MAX_FANS];
    char fan_labels[SMC_READER_MAX_FANS][16];
} SMCThermalSnapshot;

bool smc_thermal_available(void);
bool smc_thermal_read(SMCThermalSnapshot *out);
bool smc_snapshot_cpu_core_valid(const SMCThermalSnapshot *snapshot, int index);
double smc_snapshot_cpu_core_celsius(const SMCThermalSnapshot *snapshot, int index);
const char *smc_snapshot_gpu_discrete_name(const SMCThermalSnapshot *snapshot);
const char *smc_snapshot_fan_label(const SMCThermalSnapshot *snapshot, int index);
double smc_snapshot_fan_rpm(const SMCThermalSnapshot *snapshot, int index);
double smc_snapshot_fan_max_rpm(const SMCThermalSnapshot *snapshot, int index);

#endif