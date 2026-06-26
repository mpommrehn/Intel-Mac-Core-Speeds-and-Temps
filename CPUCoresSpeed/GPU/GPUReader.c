#include "GPUReader.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <string.h>

static bool cf_number_to_double(CFTypeRef value, double *out) {
    if (!value || !out || CFGetTypeID(value) != CFNumberGetTypeID()) {
        return false;
    }
    return CFNumberGetValue((CFNumberRef)value, kCFNumberDoubleType, out);
}

static bool perf_dict_value(CFDictionaryRef perf, const char *key, double *out) {
    if (!perf || !key || !out) {
        return false;
    }
    CFStringRef cf_key = CFStringCreateWithCString(kCFAllocatorDefault, key, kCFStringEncodingUTF8);
    if (!cf_key) {
        return false;
    }
    CFTypeRef value = CFDictionaryGetValue(perf, cf_key);
    bool ok = cf_number_to_double(value, out);
    CFRelease(cf_key);
    return ok;
}

static bool read_perf_stats(io_registry_entry_t entry, GPUPerformanceSnapshot *out, bool *is_discrete) {
    CFMutableDictionaryRef props = NULL;
    if (IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) != KERN_SUCCESS || !props) {
        return false;
    }

    CFTypeRef perf_value = CFDictionaryGetValue(props, CFSTR("PerformanceStatistics"));
    if (!perf_value || CFGetTypeID(perf_value) != CFDictionaryGetTypeID()) {
        CFRelease(props);
        return false;
    }

    CFDictionaryRef perf = (CFDictionaryRef)perf_value;
    double core_clock = 0.0;
    double mem_clock = 0.0;
    double util = 0.0;
    double power = 0.0;
    bool has_core_clock = perf_dict_value(perf, "Core Clock(MHz)", &core_clock);
    bool has_util = perf_dict_value(perf, "Device Utilization %", &util);
    if (!has_util) {
        has_util = perf_dict_value(perf, "GPU Activity(%)", &util);
    }
    perf_dict_value(perf, "Memory Clock(MHz)", &mem_clock);
    perf_dict_value(perf, "Total Power(W)", &power);

    double max_mhz = 0.0;
    CFTypeRef config_value = CFDictionaryGetValue(props, CFSTR("GPUConfigurationVariable"));
    if (config_value && CFGetTypeID(config_value) == CFDictionaryGetTypeID()) {
        double sys_clk = 0.0;
        if (perf_dict_value((CFDictionaryRef)config_value, "SysClkFreq", &sys_clk) && sys_clk > 1000.0) {
            max_mhz = sys_clk / 100.0;
        }
    }

    CFRelease(props);

    if (has_core_clock && core_clock > 0.0) {
        out->discrete_valid = true;
        out->discrete_core_mhz = core_clock;
        out->discrete_mem_mhz = mem_clock;
        out->discrete_utilization = util;
        out->discrete_power_w = power;
        if (max_mhz > 0.0) {
            out->discrete_max_mhz = max_mhz;
        }
        if (out->discrete_name[0] == '\0') {
            strncpy(out->discrete_name, "AMD GPU", sizeof(out->discrete_name) - 1);
        }
        if (is_discrete) {
            *is_discrete = true;
        }
        return true;
    }

    if (has_util) {
        out->integrated_valid = true;
        out->integrated_utilization = util;
        if (is_discrete) {
            *is_discrete = false;
        }
        return true;
    }

    return false;
}

bool gpu_performance_read(GPUPerformanceSnapshot *out) {
    if (!out) {
        return false;
    }
    memset(out, 0, sizeof(*out));
    strncpy(out->discrete_name, "AMD GPU", sizeof(out->discrete_name) - 1);

    io_iterator_t iterator = IO_OBJECT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) != KERN_SUCCESS) {
        return false;
    }

    io_registry_entry_t entry;
    while ((entry = IOIteratorNext(iterator)) != 0) {
        bool is_discrete = false;
        if (read_perf_stats(entry, out, &is_discrete)) {
            if (is_discrete) {
                out->available = true;
            } else if (!out->integrated_valid) {
                out->available = true;
            }
        }
        IOObjectRelease(entry);
    }
    IOObjectRelease(iterator);

    if (out->discrete_valid) {
        double max_ref = out->discrete_max_mhz > 0.0 ? out->discrete_max_mhz : 1300.0;
        out->discrete_throttled = out->discrete_utilization > 20.0 && out->discrete_core_mhz < max_ref * 0.35;
        out->available = true;
    }

    return out->available;
}

bool gpu_snapshot_discrete_valid(const GPUPerformanceSnapshot *snapshot) {
    return snapshot && snapshot->discrete_valid;
}

double gpu_snapshot_discrete_core_mhz(const GPUPerformanceSnapshot *snapshot) {
    return snapshot && snapshot->discrete_valid ? snapshot->discrete_core_mhz : 0.0;
}

double gpu_snapshot_discrete_utilization(const GPUPerformanceSnapshot *snapshot) {
    return snapshot && snapshot->discrete_valid ? snapshot->discrete_utilization : 0.0;
}

double gpu_snapshot_discrete_power_w(const GPUPerformanceSnapshot *snapshot) {
    return snapshot && snapshot->discrete_valid ? snapshot->discrete_power_w : 0.0;
}

bool gpu_snapshot_integrated_valid(const GPUPerformanceSnapshot *snapshot) {
    return snapshot && snapshot->integrated_valid;
}

double gpu_snapshot_integrated_utilization(const GPUPerformanceSnapshot *snapshot) {
    return snapshot && snapshot->integrated_valid ? snapshot->integrated_utilization : 0.0;
}

bool gpu_snapshot_discrete_throttled(const GPUPerformanceSnapshot *snapshot) {
    return snapshot && snapshot->discrete_throttled;
}

const char *gpu_snapshot_discrete_name(const GPUPerformanceSnapshot *snapshot) {
    if (!snapshot) {
        return "";
    }
    return snapshot->discrete_name;
}