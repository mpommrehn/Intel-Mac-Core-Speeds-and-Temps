#include "PowerReader.h"

#include <ctype.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <unistd.h>

#define POWER_CACHE_STALE_MS 5000

static PackagePowerSnapshot g_cached_power;
static pthread_mutex_t g_power_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_t g_power_thread;
static volatile int g_power_thread_running = 0;

static uint64_t now_ms(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (uint64_t)tv.tv_sec * 1000u + (uint64_t)tv.tv_usec / 1000u;
}

static void trim_line(char *line) {
    if (!line) {
        return;
    }
    size_t len = strlen(line);
    while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r' || isspace((unsigned char)line[len - 1]))) {
        line[--len] = '\0';
    }
}

static bool parse_power_value(const char *line, double *out_watts) {
    if (!line || !out_watts) {
        return false;
    }
    const char *colon = strchr(line, ':');
    if (!colon) {
        return false;
    }

    const char *cursor = colon + 1;
    while (*cursor && isspace((unsigned char)*cursor)) {
        cursor++;
    }

    char *end = NULL;
    double value = strtod(cursor, &end);
    if (end == cursor) {
        return false;
    }

    while (*end && isspace((unsigned char)*end)) {
        end++;
    }

    if (strncmp(end, "mW", 2) == 0) {
        value /= 1000.0;
    }

    *out_watts = value;
    return true;
}

static bool line_matches_power_key(const char *line, const char *key) {
    if (!line || !key) {
        return false;
    }
    const char *hit = strstr(line, key);
    if (!hit) {
        return false;
    }
    return hit == line || !isalnum((unsigned char)hit[-1]);
}

static void append_limit(char *dest, size_t dest_len, const char *label) {
    if (!dest || dest_len == 0 || !label || label[0] == '\0') {
        return;
    }
    size_t used = strlen(dest);
    if (used > 0) {
        if (used + 2 < dest_len) {
            strncat(dest, ", ", dest_len - used - 1);
            used = strlen(dest);
        } else {
            return;
        }
    }
    strncat(dest, label, dest_len - used - 1);
}

static void parse_plimit_line(const char *line, PackagePowerSnapshot *out) {
    if (!line || !out) {
        return;
    }

    if (strstr(line, "PL1") && (strstr(line, "active") || strstr(line, "Active") || strstr(line, "limit"))) {
        append_limit(out->active_limits, sizeof(out->active_limits), "PL1");
    } else if (strstr(line, "PL2") || strstr(line, "PL3")) {
        if (strstr(line, "active") || strstr(line, "Active") || strstr(line, "limit")) {
            append_limit(out->active_limits, sizeof(out->active_limits), "PL2");
        }
    } else if (line_matches_power_key(line, "CPU LIMIT THERMAL") || strstr(line, "Thermal Limit")) {
        append_limit(out->active_limits, sizeof(out->active_limits), "THERMAL");
    } else if (strstr(line, "PROCHOT")) {
        append_limit(out->active_limits, sizeof(out->active_limits), "PROCHOT");
    } else if (strstr(line, "VR_TDC") || strstr(line, "VR TDC")) {
        append_limit(out->active_limits, sizeof(out->active_limits), "VR_TDC");
    } else if (strstr(line, "RATL")) {
        append_limit(out->active_limits, sizeof(out->active_limits), "RATL");
    } else if (strstr(line, "MAX_TURBO") || strstr(line, "Turbo Attenuation")) {
        append_limit(out->active_limits, sizeof(out->active_limits), "TURBO");
    }
}

static bool powermetrics_sample(PackagePowerSnapshot *out) {
    if (!out || geteuid() != 0) {
        return false;
    }

    memset(out, 0, sizeof(*out));

    FILE *fp = popen("/usr/bin/powermetrics -n 1 -i 400 --samplers cpu_power,gpu_power --show-plimits 2>/dev/null", "r");
    if (!fp) {
        return false;
    }

    char line[512];
    bool saw_power = false;
    while (fgets(line, sizeof(line), fp)) {
        trim_line(line);
        if (line[0] == '\0') {
            continue;
        }

        double watts = 0.0;
        if (line_matches_power_key(line, "Package Power") || line_matches_power_key(line, "Processor Power")) {
            if (parse_power_value(line, &watts)) {
                out->package_power_w = watts;
                saw_power = true;
            }
        } else if (line_matches_power_key(line, "CPU Power") || line_matches_power_key(line, "IA Power")) {
            if (parse_power_value(line, &watts)) {
                out->cpu_power_w = watts;
                saw_power = true;
            }
        } else if (line_matches_power_key(line, "GT Power") || line_matches_power_key(line, "GPU Power")) {
            if (parse_power_value(line, &watts)) {
                if (out->gt_power_w <= 0.0) {
                    out->gt_power_w = watts;
                }
                out->gpu_sampler_power_w = watts;
                saw_power = true;
            }
        } else if (line_matches_power_key(line, "DRAM Power")) {
            if (parse_power_value(line, &watts)) {
                out->dram_power_w = watts;
                saw_power = true;
            }
        } else if (line_matches_power_key(line, "Combined Power")) {
            if (parse_power_value(line, &watts) && out->package_power_w <= 0.0) {
                out->package_power_w = watts;
                saw_power = true;
            }
        }

        if (strstr(line, "LIMIT") || strstr(line, "PLimit") || strstr(line, "limit")) {
            parse_plimit_line(line, out);
        }
    }

    int status = pclose(fp);
    if (status != 0 && !saw_power) {
        return false;
    }

    if (out->package_power_w <= 0.0 && out->cpu_power_w > 0.0) {
        out->package_power_w = out->cpu_power_w + out->gt_power_w + out->dram_power_w;
    }

    out->valid = saw_power;
    out->sampled_at_ms = now_ms();
    return out->valid;
}

static void *power_poll_thread(void *arg) {
    (void)arg;
    while (g_power_thread_running) {
        PackagePowerSnapshot snap;
        if (powermetrics_sample(&snap)) {
            pthread_mutex_lock(&g_power_lock);
            g_cached_power = snap;
            pthread_mutex_unlock(&g_power_lock);
        }
        for (int i = 0; i < 20 && g_power_thread_running; i++) {
            usleep(100000);
        }
    }
    return NULL;
}

void package_power_poll_start(void) {
    if (geteuid() != 0) {
        return;
    }
    if (g_power_thread_running) {
        return;
    }
    g_power_thread_running = 1;
    pthread_create(&g_power_thread, NULL, power_poll_thread, NULL);
    pthread_detach(g_power_thread);
}

void package_power_poll_stop(void) {
    g_power_thread_running = 0;
}

bool package_power_read_cached(PackagePowerSnapshot *out) {
    if (!out) {
        return false;
    }
    memset(out, 0, sizeof(*out));

    pthread_mutex_lock(&g_power_lock);
    *out = g_cached_power;
    pthread_mutex_unlock(&g_power_lock);

    if (!out->valid) {
        return false;
    }

    uint64_t age_ms = now_ms() - out->sampled_at_ms;
    if (age_ms > POWER_CACHE_STALE_MS) {
        out->valid = false;
        return false;
    }
    return true;
}