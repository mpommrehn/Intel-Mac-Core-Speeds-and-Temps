#ifndef GPU_READER_H
#define GPU_READER_H

#include <stdbool.h>

typedef struct {
    bool available;
    bool discrete_valid;
    double discrete_core_mhz;
    double discrete_mem_mhz;
    double discrete_utilization;
    double discrete_power_w;
    double discrete_max_mhz;
    char discrete_name[64];
    bool integrated_valid;
    double integrated_utilization;
    bool discrete_throttled;
} GPUPerformanceSnapshot;

bool gpu_performance_read(GPUPerformanceSnapshot *out);
bool gpu_snapshot_discrete_valid(const GPUPerformanceSnapshot *snapshot);
double gpu_snapshot_discrete_core_mhz(const GPUPerformanceSnapshot *snapshot);
double gpu_snapshot_discrete_utilization(const GPUPerformanceSnapshot *snapshot);
double gpu_snapshot_discrete_power_w(const GPUPerformanceSnapshot *snapshot);
bool gpu_snapshot_integrated_valid(const GPUPerformanceSnapshot *snapshot);
double gpu_snapshot_integrated_utilization(const GPUPerformanceSnapshot *snapshot);
bool gpu_snapshot_discrete_throttled(const GPUPerformanceSnapshot *snapshot);
const char *gpu_snapshot_discrete_name(const GPUPerformanceSnapshot *snapshot);

#endif