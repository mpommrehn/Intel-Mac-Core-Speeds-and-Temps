#include "SMCReader.h"

#include "smc_types.h"

#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>

static io_connect_t g_smc_conn = 0;
static int g_smc_open_attempted = 0;

static double smc_decode_sp78(const SMCVal_t *val) {
    if (val->dataSize != 2) {
        return 0.0;
    }
    int16_t raw = (int16_t)(((val->bytes[0] & 0xff) << 8) | (val->bytes[1] & 0xff));
    return (double)raw / 256.0;
}

static double smc_decode_fpe2(const SMCVal_t *val) {
    if (val->dataSize != 2) {
        return 0.0;
    }
    uint16_t raw = (uint16_t)(((val->bytes[0] & 0xff) << 8) | (val->bytes[1] & 0xff));
    return (double)raw / 4.0;
}

static double smc_decode_temp(const SMCVal_t *val) {
    if (val->dataSize == 0) {
        return 0.0;
    }
    if (strncmp(val->dataType, DATATYPE_SP78, 4) == 0) {
        return smc_decode_sp78(val);
    }
    if (strncmp(val->dataType, DATATYPE_FPE2, 4) == 0) {
        return smc_decode_fpe2(val);
    }
    return 0.0;
}

static double smc_decode_rpm(const SMCVal_t *val) {
    if (val->dataSize == 0) {
        return 0.0;
    }
    if (strncmp(val->dataType, DATATYPE_FLT, 4) == 0 && val->dataSize == 4) {
        float rpm = 0.0f;
        memcpy(&rpm, val->bytes, sizeof(rpm));
        return (double)rpm;
    }
    if (strncmp(val->dataType, DATATYPE_FPE2, 4) == 0) {
        return smc_decode_fpe2(val);
    }
    if (strncmp(val->dataType, DATATYPE_UINT16, 4) == 0) {
        return (double)(((val->bytes[0] & 0xff) << 8) | (val->bytes[1] & 0xff));
    }
    return 0.0;
}

static bool smc_ensure_open(void) {
    if (g_smc_conn) {
        return true;
    }
    if (g_smc_open_attempted) {
        return false;
    }
    g_smc_open_attempted = 1;

    kern_return_t result = SMCOpen(&g_smc_conn);
    return result == KERN_SUCCESS && g_smc_conn != 0;
}

static bool smc_read_key_value(const char *key_name, SMCVal_t *val) {
    if (!smc_ensure_open()) {
        return false;
    }
    UInt32Char_t key = {0};
    strncpy(key, key_name, sizeof(key) - 1);
    return SMCReadKey2(key, val, g_smc_conn) == KERN_SUCCESS;
}

static void smc_read_temp(const char *key, double *out, bool *valid) {
    SMCVal_t val;
    if (!smc_read_key_value(key, &val)) {
        *valid = false;
        return;
    }
    double decoded = smc_decode_temp(&val);
    if (decoded <= 0.0) {
        *valid = false;
        return;
    }
    *out = decoded;
    *valid = true;
}

static void smc_read_rpm(const char *key, double *out, bool *valid) {
    SMCVal_t val;
    if (!smc_read_key_value(key, &val)) {
        *valid = false;
        return;
    }
    double decoded = smc_decode_rpm(&val);
    if (decoded < 0.0) {
        *valid = false;
        return;
    }
    *out = decoded;
    *valid = true;
}

static void sysctl_string(const char *name, char *out, size_t out_len) {
    size_t len = out_len;
    if (sysctlbyname(name, out, &len, NULL, 0) != 0) {
        snprintf(out, out_len, "");
    }
}

static bool sysctl_has_amd_discrete_gpu(void) {
    io_iterator_t iterator = IO_OBJECT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPCIDevice"), &iterator) != KERN_SUCCESS) {
        return false;
    }

    bool found = false;
    io_registry_entry_t entry;
    while ((entry = IOIteratorNext(iterator)) != 0) {
        CFTypeRef model = IORegistryEntryCreateCFProperty(entry, CFSTR("model"), kCFAllocatorDefault, 0);
        if (model && CFGetTypeID(model) == CFDataGetTypeID()) {
            const UInt8 *bytes = CFDataGetBytePtr((CFDataRef)model);
            CFIndex length = CFDataGetLength((CFDataRef)model);
            if (bytes && length > 2) {
                char name[128] = {0};
                size_t copy_len = (size_t)length - 2;
                if (copy_len >= sizeof(name)) {
                    copy_len = sizeof(name) - 1;
                }
                memcpy(name, bytes + 1, copy_len);
                if (strstr(name, "Radeon") != NULL || strstr(name, "AMD") != NULL) {
                    found = true;
                }
            }
        }
        if (model) {
            CFRelease(model);
        }
        IOObjectRelease(entry);
        if (found) {
            break;
        }
    }
    IOObjectRelease(iterator);
    return found;
}

typedef struct {
    const char *per_core_key;
    const char *cpu_average_key;
    const char *cpu_average_fallback_key;
    const char *cpu_proximity_key;
    const char *cpu_max_key;
    const char *gpu_discrete_key;
    const char *gpu_proximity_key;
    int core_key_base_index;
} SMCSensorProfile;

static SMCSensorProfile smc_profile_for_model(const char *model) {
    static const SMCSensorProfile mbp16 = {
        .per_core_key = "TC%dC",
        .cpu_average_key = "TCXC",
        .cpu_average_fallback_key = "TCGC",
        .cpu_proximity_key = "TC0P",
        .cpu_max_key = "TCMX",
        .gpu_discrete_key = "TGDD",
        .gpu_proximity_key = "TG0P",
        .core_key_base_index = 1,
    };

    static const SMCSensorProfile generic = {
        .per_core_key = "TC%dC",
        .cpu_average_key = "TCXC",
        .cpu_average_fallback_key = "TCGC",
        .cpu_proximity_key = "TC0P",
        .cpu_max_key = "TCMX",
        .gpu_discrete_key = "TGDD",
        .gpu_proximity_key = "TG0P",
        .core_key_base_index = 0,
    };

    if (strncmp(model, "MacBookPro16,", 13) == 0 ||
        strncmp(model, "MacBookPro15,", 13) == 0 ||
        strncmp(model, "MacBookPro14,", 13) == 0 ||
        strncmp(model, "iMac20,", 7) == 0 ||
        strncmp(model, "iMac19,", 7) == 0) {
        return mbp16;
    }
    return generic;
}

bool smc_thermal_available(void) {
    return smc_ensure_open();
}

bool smc_thermal_read(SMCThermalSnapshot *out) {
    if (!out) {
        return false;
    }
    memset(out, 0, sizeof(*out));

    if (!smc_ensure_open()) {
        return false;
    }

    char model[64] = {0};
    sysctl_string("hw.model", model, sizeof(model));
    SMCSensorProfile profile = smc_profile_for_model(model);

    int physical = 0;
    size_t physical_len = sizeof(physical);
    if (sysctlbyname("hw.physicalcpu", &physical, &physical_len, NULL, 0) != 0 || physical <= 0) {
        physical = 8;
    }
    if (physical > SMC_READER_MAX_PHYSICAL_CORES) {
        physical = SMC_READER_MAX_PHYSICAL_CORES;
    }
    out->physical_core_count = physical;

    for (int core = 0; core < physical; core++) {
        char key[8];
        snprintf(key, sizeof(key), profile.per_core_key, core + profile.core_key_base_index);
        smc_read_temp(key, &out->cpu_core_celsius[core], &out->cpu_core_valid[core]);
    }

    smc_read_temp(profile.cpu_average_key, &out->cpu_average_celsius, &out->cpu_average_valid);
    if (!out->cpu_average_valid && profile.cpu_average_fallback_key) {
        smc_read_temp(profile.cpu_average_fallback_key, &out->cpu_average_celsius, &out->cpu_average_valid);
    }
    smc_read_temp(profile.cpu_proximity_key, &out->cpu_proximity_celsius, &out->cpu_proximity_valid);
    smc_read_temp(profile.cpu_max_key, &out->cpu_max_celsius, &out->cpu_max_valid);

    if (sysctl_has_amd_discrete_gpu()) {
        strncpy(out->gpu_discrete_name, "AMD GPU", sizeof(out->gpu_discrete_name) - 1);
        smc_read_temp(profile.gpu_discrete_key, &out->gpu_discrete_celsius, &out->gpu_discrete_valid);
    } else {
        strncpy(out->gpu_discrete_name, "Discrete GPU", sizeof(out->gpu_discrete_name) - 1);
    }
    smc_read_temp(profile.gpu_proximity_key, &out->gpu_proximity_celsius, &out->gpu_proximity_valid);

    SMCVal_t fan_count_val;
    int total_fans = 0;
    if (smc_read_key_value("FNum", &fan_count_val) && fan_count_val.dataSize > 0) {
        total_fans = (int)fan_count_val.bytes[0];
    }
    if (total_fans <= 0 || total_fans > SMC_READER_MAX_FANS) {
        total_fans = 2;
    }
    out->fan_count = total_fans;

    static const char *fan_nums = "0123456789";
    static const char *default_labels[SMC_READER_MAX_FANS] = {"Left", "Right", "Fan 2", "Fan 3"};
    for (int i = 0; i < total_fans && i < SMC_READER_MAX_FANS; i++) {
        char key[8];
        bool valid = false;

        snprintf(key, sizeof(key), "F%cAc", fan_nums[i]);
        smc_read_rpm(key, &out->fan_rpm[i], &valid);
        if (!valid) {
            out->fan_rpm[i] = 0.0;
        }

        snprintf(key, sizeof(key), "F%cMx", fan_nums[i]);
        valid = false;
        smc_read_rpm(key, &out->fan_max_rpm[i], &valid);
        if (!valid || out->fan_max_rpm[i] <= 0.0) {
            out->fan_max_rpm[i] = 6000.0;
        }

        strncpy(out->fan_labels[i], default_labels[i], sizeof(out->fan_labels[i]) - 1);
    }

    out->available = out->cpu_proximity_valid || out->cpu_average_valid || out->cpu_core_valid[0] || out->fan_rpm[0] > 0.0;
    return out->available;
}

bool smc_snapshot_cpu_core_valid(const SMCThermalSnapshot *snapshot, int index) {
    if (!snapshot || index < 0 || index >= SMC_READER_MAX_PHYSICAL_CORES) {
        return false;
    }
    return snapshot->cpu_core_valid[index];
}

double smc_snapshot_cpu_core_celsius(const SMCThermalSnapshot *snapshot, int index) {
    if (!snapshot || index < 0 || index >= SMC_READER_MAX_PHYSICAL_CORES) {
        return 0.0;
    }
    return snapshot->cpu_core_celsius[index];
}

const char *smc_snapshot_gpu_discrete_name(const SMCThermalSnapshot *snapshot) {
    if (!snapshot) {
        return "";
    }
    return snapshot->gpu_discrete_name;
}

const char *smc_snapshot_fan_label(const SMCThermalSnapshot *snapshot, int index) {
    if (!snapshot || index < 0 || index >= SMC_READER_MAX_FANS) {
        return "";
    }
    return snapshot->fan_labels[index];
}

double smc_snapshot_fan_rpm(const SMCThermalSnapshot *snapshot, int index) {
    if (!snapshot || index < 0 || index >= SMC_READER_MAX_FANS) {
        return 0.0;
    }
    return snapshot->fan_rpm[index];
}

double smc_snapshot_fan_max_rpm(const SMCThermalSnapshot *snapshot, int index) {
    if (!snapshot || index < 0 || index >= SMC_READER_MAX_FANS) {
        return 0.0;
    }
    return snapshot->fan_max_rpm[index];
}