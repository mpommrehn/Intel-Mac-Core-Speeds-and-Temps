#include "XCPMReader.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <mach/mach.h>
#include <mach/processor_info.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <unistd.h>

#define XCPM_GET_PSTATE_TABLE 0x20005801
#define XCPM_GET_PSTATE_CTRS 0x2000580D
#define XCPM_ENABLE_PSTATE_CTRS 0x2000580E
#define XCPM_GET_QOS_NAMES 0x20005816
#define XCPM_GET_QOS_TIMES 0x20005817

#define XCPM_MAX_PSTATES 64
#define XCPM_MAX_QOS 32

typedef struct {
    uint32_t pstate_id;
    uint32_t nominal_frequency;
    uint32_t unknown;
    uint32_t reserved;
} xcpm_pstate_t;

typedef struct {
    uint32_t high_frequency_modes_turbo[2];
    uint32_t high_frequency_modes_nonturbo[2];
    uint32_t max_efficient_frequency;
    uint32_t state_count;
    xcpm_pstate_t states[XCPM_MAX_PSTATES];
} xcpm_pstate_table_t;

typedef struct {
    uint32_t ncpus;
    uint32_t nqos;
    uint64_t time[XCPM_MAX_QOS][XCPM_READER_MAX_CORES];
} xcpm_qos_times_t;

typedef struct {
    uint32_t nqos;
    char names[XCPM_MAX_QOS][16];
    uint16_t scales[XCPM_MAX_QOS][32];
    uint8_t min_index[XCPM_MAX_QOS];
    uint8_t max_index[XCPM_MAX_QOS];
} xcpm_qos_names_t;

static int open_xcpm(void) {
    int fd = open("/dev/xcpm", O_RDONLY);
    return fd;
}

static double host_cpu_utilization(int core_index, processor_info_array_t cpu_info, processor_info_array_t prev_info, int prev_valid) {
    if (!cpu_info) {
        return 0.0;
    }

    uint32_t user = cpu_info[CPU_STATE_MAX * core_index + CPU_STATE_USER];
    uint32_t system = cpu_info[CPU_STATE_MAX * core_index + CPU_STATE_SYSTEM];
    uint32_t nice = cpu_info[CPU_STATE_MAX * core_index + CPU_STATE_NICE];
    uint32_t idle = cpu_info[CPU_STATE_MAX * core_index + CPU_STATE_IDLE];

    if (prev_valid && prev_info) {
        user -= prev_info[CPU_STATE_MAX * core_index + CPU_STATE_USER];
        system -= prev_info[CPU_STATE_MAX * core_index + CPU_STATE_SYSTEM];
        nice -= prev_info[CPU_STATE_MAX * core_index + CPU_STATE_NICE];
        idle -= prev_info[CPU_STATE_MAX * core_index + CPU_STATE_IDLE];
    }

    uint32_t active = user + system + nice;
    uint32_t total = active + idle;
    if (total == 0) {
        return 0.0;
    }
    return (double)active / (double)total;
}

static int read_cpu_load(processor_info_array_t *info_out, natural_t *count_out, mach_msg_type_number_t *msg_count_out) {
    processor_info_array_t info = NULL;
    mach_msg_type_number_t count = 0;
    natural_t ncpus = 0;

    kern_return_t kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &ncpus, &info, &count);
    if (kr != KERN_SUCCESS) {
        return -1;
    }

    *info_out = info;
    *count_out = ncpus;
    *msg_count_out = count;
    return 0;
}

static void sysctl_string(const char *name, char *out, size_t out_len) {
    size_t len = out_len;
    if (sysctlbyname(name, out, &len, NULL, 0) != 0) {
        snprintf(out, out_len, "Unknown CPU");
    }
}

static uint32_t frequency_for_qos_index(const xcpm_pstate_table_t *table, uint16_t scale_index) {
    if (!table || table->state_count == 0) {
        return 0;
    }
    if (scale_index >= table->state_count) {
        return table->states[table->state_count - 1].nominal_frequency;
    }
    return table->states[scale_index].nominal_frequency;
}

static uint32_t frequency_for_qos_class(const xcpm_pstate_table_t *table,
                                        const xcpm_qos_names_t *qos_names,
                                        uint32_t qos_index,
                                        int core_index) {
    if (!table || !qos_names || core_index < 0 || core_index >= 32) {
        return 0;
    }

    uint16_t scale = qos_names->scales[qos_index][core_index];
    uint32_t mhz = frequency_for_qos_index(table, scale);
    if (mhz > 0) {
        return mhz;
    }

    uint8_t min_i = qos_names->min_index[qos_index];
    uint8_t max_i = qos_names->max_index[qos_index];
    if (min_i < table->state_count && max_i < table->state_count) {
        return (frequency_for_qos_index(table, min_i) + frequency_for_qos_index(table, max_i)) / 2;
    }

    if (table->max_efficient_frequency > 0) {
        return table->max_efficient_frequency;
    }
    if (table->state_count > 0) {
        return table->states[table->state_count - 1].nominal_frequency;
    }
    return 0;
}

static double physical_core_frequency_mhz(const xcpm_pstate_table_t *table,
                                        const xcpm_qos_times_t *qos_times,
                                        const xcpm_qos_names_t *qos_names,
                                        int physical_index,
                                        int logical_core_count) {
    double weighted = 0.0;
    double total_time = 0.0;
    int logical_a = physical_index * 2;
    int logical_b = logical_a + 1;

    if (!table || !qos_times || !qos_names || physical_index < 0) {
        return 0.0;
    }

    for (uint32_t q = 0; q < qos_times->nqos && q < qos_names->nqos; q++) {
        uint64_t t = 0;
        if (logical_a >= 0 && logical_a < logical_core_count && logical_a < (int)qos_times->ncpus) {
            t += qos_times->time[q][logical_a];
        }
        if (logical_b >= 0 && logical_b < logical_core_count && logical_b < (int)qos_times->ncpus) {
            t += qos_times->time[q][logical_b];
        }
        if (t == 0) {
            continue;
        }

        uint32_t mhz = frequency_for_qos_class(table, qos_names, q, physical_index);
        if (mhz == 0) {
            continue;
        }

        weighted += (double)mhz * (double)t;
        total_time += (double)t;
    }

    if (total_time <= 0.0) {
        return 0.0;
    }
    return weighted / total_time;
}

static double package_frequency_from_counters(const xcpm_pstate_table_t *table, int fd) {
    if (!table || table->state_count == 0 || fd < 0) {
        return 0.0;
    }

    ioctl(fd, XCPM_ENABLE_PSTATE_CTRS, NULL);

    uint64_t *a = calloc(table->state_count, sizeof(uint64_t));
    uint64_t *b = calloc(table->state_count, sizeof(uint64_t));
    if (!a || !b) {
        free(a);
        free(b);
        return 0.0;
    }

    if (ioctl(fd, XCPM_GET_PSTATE_CTRS, a) != 0) {
        free(a);
        free(b);
        return 0.0;
    }

    usleep(200000);

    if (ioctl(fd, XCPM_GET_PSTATE_CTRS, b) != 0) {
        free(a);
        free(b);
        return 0.0;
    }

    double sum_delta = 0.0;
    for (uint32_t i = 0; i < table->state_count; i++) {
        sum_delta += (double)(b[i] - a[i]);
    }

    double freq = 0.0;
    if (sum_delta > 0.0) {
        for (uint32_t i = 0; i < table->state_count; i++) {
            double portion = (double)(b[i] - a[i]) / sum_delta;
            freq += portion * (double)table->states[i].nominal_frequency;
        }
    }

    free(a);
    free(b);
    return freq;
}

bool xcpm_is_intel_mac(void) {
    char brand[128] = {0};
    size_t len = sizeof(brand);
    if (sysctlbyname("machdep.cpu.brand_string", brand, &len, NULL, 0) != 0) {
        return false;
    }
    return strstr(brand, "Intel") != NULL;
}

bool xcpm_can_access(void) {
    int fd = open_xcpm();
    if (fd < 0) {
        return false;
    }
    close(fd);
    return true;
}

void xcpm_load_pstate_table_from_iokit(uint32_t *frequencies, int *count, int max_count) {
    if (!frequencies || !count) {
        return;
    }
    *count = 0;

    io_iterator_t iterator = IO_OBJECT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleACPICPU"), &iterator) != KERN_SUCCESS) {
        return;
    }

    io_registry_entry_t entry = IOIteratorNext(iterator);
    if (entry) {
        CFMutableDictionaryRef props = NULL;
        if (IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS && props) {
            CFTypeRef pstates = CFDictionaryGetValue(props, CFSTR("CPUPStates"));
            if (pstates && CFGetTypeID(pstates) == CFArrayGetTypeID()) {
                CFIndex n = CFArrayGetCount((CFArrayRef)pstates);
                for (CFIndex i = 0; i < n && *count < max_count; i++) {
                    CFDictionaryRef item = (CFDictionaryRef)CFArrayGetValueAtIndex((CFArrayRef)pstates, i);
                    CFTypeRef freq = CFDictionaryGetValue(item, CFSTR("Frequency"));
                    if (freq && CFGetTypeID(freq) == CFNumberGetTypeID()) {
                        int value = 0;
                        if (CFNumberGetValue((CFNumberRef)freq, kCFNumberIntType, &value)) {
                            frequencies[*count] = (uint32_t)value;
                            (*count)++;
                        }
                    }
                }
            }
            CFRelease(props);
        }
        IOObjectRelease(entry);
    }

    IOObjectRelease(iterator);
}

const char *xcpm_snapshot_cpu_brand(const XCPMSnapshot *snapshot) {
    if (!snapshot) {
        return "";
    }
    return snapshot->cpu_brand;
}

XCPMCoreSample xcpm_snapshot_core(const XCPMSnapshot *snapshot, int index) {
    XCPMCoreSample empty = {0};
    if (!snapshot || index < 0 || index >= snapshot->core_count || index >= XCPM_READER_MAX_CORES) {
        return empty;
    }
    return snapshot->cores[index];
}

int xcpm_read_snapshot(XCPMSnapshot *out) {
    if (!out) {
        return EINVAL;
    }
    memset(out, 0, sizeof(*out));

    sysctl_string("machdep.cpu.brand_string", out->cpu_brand, sizeof(out->cpu_brand));

    uint64_t base_hz = 0;
    size_t base_len = sizeof(base_hz);
    sysctlbyname("hw.cpufrequency", &base_hz, &base_len, NULL, 0);
    out->base_frequency_mhz = (double)base_hz / 1000000.0;

    int logical = 0;
    size_t logical_len = sizeof(logical);
    sysctlbyname("hw.logicalcpu", &logical, &logical_len, NULL, 0);
    if (logical <= 0 || logical > XCPM_READER_MAX_CORES) {
        return EINVAL;
    }
    out->core_count = logical;

    static processor_info_array_t prev_load = NULL;
    static mach_msg_type_number_t prev_load_count = 0;
    static int prev_load_valid = 0;

    processor_info_array_t load_info = NULL;
    natural_t load_count = 0;
    mach_msg_type_number_t load_msg_count = 0;
    if (read_cpu_load(&load_info, &load_count, &load_msg_count) == 0) {
        for (int i = 0; i < out->core_count && i < (int)load_count; i++) {
            out->cores[i].core_id = i;
            out->cores[i].utilization = host_cpu_utilization(i, load_info, prev_load, prev_load_valid);
        }

        if (prev_load_valid && prev_load) {
            vm_deallocate(mach_task_self(), (vm_address_t)prev_load, prev_load_count * sizeof(integer_t));
        }

        prev_load = load_info;
        prev_load_count = load_msg_count;
        prev_load_valid = 1;
    }

    int fd = open_xcpm();
    if (fd < 0) {
        for (int i = 0; i < out->core_count; i++) {
            out->cores[i].frequency_mhz = out->base_frequency_mhz;
        }
        out->package_frequency_mhz = out->base_frequency_mhz;
        return EPERM;
    }

    xcpm_pstate_table_t table;
    memset(&table, 0, sizeof(table));
    if (ioctl(fd, XCPM_GET_PSTATE_TABLE, &table) != 0) {
        close(fd);
        return errno;
    }

    if (table.high_frequency_modes_turbo[1] > 0) {
        out->max_turbo_mhz = (double)table.high_frequency_modes_turbo[1];
    } else if (table.state_count > 0) {
        out->max_turbo_mhz = (double)table.states[0].nominal_frequency;
    }

    xcpm_qos_names_t qos_names;
    memset(&qos_names, 0, sizeof(qos_names));
    ioctl(fd, XCPM_GET_QOS_NAMES, &qos_names);

    xcpm_qos_times_t qos_a;
    xcpm_qos_times_t qos_b;
    memset(&qos_a, 0, sizeof(qos_a));
    memset(&qos_b, 0, sizeof(qos_b));

    int qos_ok = 0;
    if (ioctl(fd, XCPM_GET_QOS_TIMES, &qos_a) == 0) {
        usleep(500000);
        if (ioctl(fd, XCPM_GET_QOS_TIMES, &qos_b) == 0 && qos_b.ncpus > 0) {
            qos_ok = 1;
            for (uint32_t q = 0; q < qos_b.nqos && q < XCPM_MAX_QOS; q++) {
                for (uint32_t c = 0; c < qos_b.ncpus && c < (uint32_t)out->core_count; c++) {
                    if (qos_b.time[q][c] >= qos_a.time[q][c]) {
                        qos_b.time[q][c] -= qos_a.time[q][c];
                    } else {
                        qos_b.time[q][c] = 0;
                    }
                }
            }
        }
    }

    out->package_frequency_mhz = package_frequency_from_counters(&table, fd);
    if (out->max_turbo_mhz > 0.0 && out->package_frequency_mhz > out->max_turbo_mhz) {
        out->package_frequency_mhz = out->max_turbo_mhz;
    }

    int physical_count = (out->core_count + 1) / 2;
    double physical_mhz[XCPM_READER_MAX_CORES / 2];
    memset(physical_mhz, 0, sizeof(physical_mhz));

    if (qos_ok) {
        double max_qos_time = 0.0;
        for (int p = 0; p < physical_count; p++) {
            double total = 0.0;
            int logical_a = p * 2;
            int logical_b = logical_a + 1;
            for (uint32_t q = 0; q < qos_b.nqos && q < qos_names.nqos; q++) {
                if (logical_a < out->core_count) {
                    total += (double)qos_b.time[q][logical_a];
                }
                if (logical_b < out->core_count) {
                    total += (double)qos_b.time[q][logical_b];
                }
            }
            if (total > max_qos_time) {
                max_qos_time = total;
            }
        }

        for (int p = 0; p < physical_count && p < (int)(sizeof(physical_mhz) / sizeof(physical_mhz[0])); p++) {
            double sampled = physical_core_frequency_mhz(&table, &qos_b, &qos_names, p, out->core_count);
            double total = 0.0;
            int logical_a = p * 2;
            int logical_b = logical_a + 1;
            for (uint32_t q = 0; q < qos_b.nqos && q < qos_names.nqos; q++) {
                if (logical_a < out->core_count) {
                    total += (double)qos_b.time[q][logical_a];
                }
                if (logical_b < out->core_count) {
                    total += (double)qos_b.time[q][logical_b];
                }
            }

            double util_a = (logical_a >= 0 && logical_a < out->core_count) ? out->cores[logical_a].utilization : 0.0;
            double util_b = (logical_b >= 0 && logical_b < out->core_count) ? out->cores[logical_b].utilization : 0.0;
            double peak_util = util_a > util_b ? util_a : util_b;

            if (sampled > 0.0 && max_qos_time > 0.0 && total >= max_qos_time * 0.02) {
                physical_mhz[p] = sampled;
            } else if (peak_util < 0.08) {
                physical_mhz[p] = out->base_frequency_mhz;
            } else if (out->package_frequency_mhz > 0.0) {
                physical_mhz[p] = out->package_frequency_mhz;
            } else {
                physical_mhz[p] = out->base_frequency_mhz;
            }

            if (out->max_turbo_mhz > 0.0 && physical_mhz[p] > out->max_turbo_mhz) {
                physical_mhz[p] = out->max_turbo_mhz;
            } else if (out->package_frequency_mhz > 0.0 && physical_mhz[p] > out->package_frequency_mhz * 1.08) {
                physical_mhz[p] = out->package_frequency_mhz;
            }

            double all_core_ceiling = out->base_frequency_mhz * 1.70;
            if (all_core_ceiling > 0.0 && peak_util < 0.35 && physical_mhz[p] > all_core_ceiling) {
                physical_mhz[p] = all_core_ceiling;
            }
        }
    }

    for (int i = 0; i < out->core_count; i++) {
        out->cores[i].core_id = i;
        int physical_index = i / 2;
        if (physical_index < physical_count && physical_mhz[physical_index] > 0.0) {
            out->cores[i].frequency_mhz = physical_mhz[physical_index];
        } else if (out->package_frequency_mhz > 0.0) {
            out->cores[i].frequency_mhz = out->package_frequency_mhz;
        } else {
            out->cores[i].frequency_mhz = out->base_frequency_mhz;
        }
    }

    if (out->package_frequency_mhz <= 0.0) {
        double sum = 0.0;
        for (int i = 0; i < out->core_count; i++) {
            sum += out->cores[i].frequency_mhz;
        }
        out->package_frequency_mhz = sum / (double)out->core_count;
    }

    close(fd);
    return 0;
}

void xcpm_print_snapshot_debug(const XCPMSnapshot *snapshot, int result) {
    if (!snapshot) {
        return;
    }
    printf("xcpm_read_snapshot result=%d\n", result);
    printf("logical_cores=%d package=%.1f MHz base=%.1f max_turbo=%.1f\n",
           snapshot->core_count,
           snapshot->package_frequency_mhz,
           snapshot->base_frequency_mhz,
           snapshot->max_turbo_mhz);
    printf("sample_window_qos=500ms sample_window_package=200ms poll_hint=500ms\n");
    printf("logical core -> physical/thread mapping: physical=logical/2 thread=logical%%2\n");
    printf("Both HT siblings share the same physical-core MHz.\n\n");

    for (int i = 0; i < snapshot->core_count; i++) {
        XCPMCoreSample sample = xcpm_snapshot_core(snapshot, i);
        printf("logical=%d physical=%d thread=%d mhz=%.1f util=%.1f%%\n",
               i,
               i / 2,
               i % 2,
               sample.frequency_mhz,
               sample.utilization * 100.0);
    }
}

void xcpm_print_frequency_debug(void) {
    XCPMSnapshot snapshot;
    int result = xcpm_read_snapshot(&snapshot);
    xcpm_print_snapshot_debug(&snapshot, result);
}