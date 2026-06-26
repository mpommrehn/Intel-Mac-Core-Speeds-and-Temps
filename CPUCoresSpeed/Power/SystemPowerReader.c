#include "PowerReader.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <string.h>

static bool cf_dict_number(CFDictionaryRef dict, const char *key, double *out) {
    if (!dict || !key || !out) {
        return false;
    }
    CFStringRef cf_key = CFStringCreateWithCString(kCFAllocatorDefault, key, kCFStringEncodingUTF8);
    if (!cf_key) {
        return false;
    }
    CFTypeRef value = CFDictionaryGetValue(dict, cf_key);
    bool ok = false;
    if (value && CFGetTypeID(value) == CFNumberGetTypeID()) {
        double number = 0.0;
        if (CFNumberGetValue((CFNumberRef)value, kCFNumberDoubleType, &number)) {
            *out = number;
            ok = true;
        }
    }
    CFRelease(cf_key);
    return ok;
}

static bool read_adapter_watts(CFDictionaryRef props, double *out) {
    CFTypeRef details = CFDictionaryGetValue(props, CFSTR("AdapterDetails"));
    if (!details || CFGetTypeID(details) != CFDictionaryGetTypeID()) {
        return false;
    }
    return cf_dict_number((CFDictionaryRef)details, "Watts", out);
}

bool system_power_read(SystemPowerSnapshot *out) {
    if (!out) {
        return false;
    }
    memset(out, 0, sizeof(*out));

    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    if (!service) {
        return false;
    }

    CFMutableDictionaryRef props = NULL;
    bool ok = false;
    if (IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS && props) {
        CFTypeRef telemetry_value = CFDictionaryGetValue(props, CFSTR("PowerTelemetryData"));
        if (telemetry_value && CFGetTypeID(telemetry_value) == CFDictionaryGetTypeID()) {
            CFDictionaryRef telemetry = (CFDictionaryRef)telemetry_value;
            double system_power_mw = 0.0;
            double adapter_loss_mw = 0.0;
            double current_ma = 0.0;
            double voltage_mv = 0.0;
            bool has_system = cf_dict_number(telemetry, "SystemPowerIn", &system_power_mw);
            cf_dict_number(telemetry, "AdapterEfficiencyLoss", &adapter_loss_mw);
            cf_dict_number(telemetry, "SystemCurrentIn", &current_ma);
            cf_dict_number(telemetry, "SystemVoltageIn", &voltage_mv);

            if (has_system && system_power_mw > 0.0) {
                out->system_power_w = system_power_mw / 1000.0;
                out->adapter_loss_w = adapter_loss_mw / 1000.0;
                out->current_a = current_ma / 1000.0;
                out->voltage_v = voltage_mv / 1000.0;
                out->wall_estimate_w = out->system_power_w + out->adapter_loss_w;
                out->valid = true;
                ok = true;
            }
        }

        CFTypeRef external = CFDictionaryGetValue(props, CFSTR("ExternalConnected"));
        if (external && CFGetTypeID(external) == CFBooleanGetTypeID()) {
            out->on_ac = CFBooleanGetValue((CFBooleanRef)external);
        }

        double adapter_watts = 0.0;
        if (read_adapter_watts(props, &adapter_watts) && adapter_watts > 0.0) {
            out->adapter_watts_max = adapter_watts;
        }

        CFRelease(props);
    }

    IOObjectRelease(service);
    return ok;
}