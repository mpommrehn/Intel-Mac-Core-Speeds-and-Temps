#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define XCPM_GET_PSTATE_TABLE 0x20005801
#define XCPM_GET_QOS_NAMES 0x20005816
#define XCPM_GET_QOS_TIMES 0x20005817

#define XCPM_MAX_PSTATES 64
#define XCPM_MAX_QOS 32
#define MAX_CORES 32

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
    uint64_t time[XCPM_MAX_QOS][MAX_CORES];
} xcpm_qos_times_t;

typedef struct {
    uint32_t nqos;
    char names[XCPM_MAX_QOS][16];
    uint16_t scales[XCPM_MAX_QOS][32];
    uint8_t min_index[XCPM_MAX_QOS];
    uint8_t max_index[XCPM_MAX_QOS];
} xcpm_qos_names_t;

static uint32_t mhz_for_scale(const xcpm_pstate_table_t *table, uint16_t scale) {
    if (!table || table->state_count == 0) return 0;
    if (scale >= table->state_count) return table->states[table->state_count - 1].nominal_frequency;
    return table->states[scale].nominal_frequency;
}

int main(void) {
    if (geteuid() != 0) {
        fprintf(stderr, "requires root\n");
        return 1;
    }

    int fd = open("/dev/xcpm", O_RDONLY);
    if (fd < 0) {
        perror("open /dev/xcpm");
        return 1;
    }

    xcpm_pstate_table_t table;
    memset(&table, 0, sizeof(table));
    if (ioctl(fd, XCPM_GET_PSTATE_TABLE, &table) != 0) {
        perror("GET_PSTATE_TABLE");
        return 1;
    }

    printf("P-state table: count=%u turbo=%u-%u eff=%u\n",
           table.state_count,
           table.high_frequency_modes_turbo[0],
           table.high_frequency_modes_turbo[1],
           table.max_efficient_frequency);
    for (uint32_t i = 0; i < table.state_count && i < 8; i++) {
        printf("  state[%u] id=%u mhz=%u\n", i, table.states[i].pstate_id, table.states[i].nominal_frequency);
    }
    if (table.state_count > 8) printf("  ...\n");

    xcpm_qos_names_t names;
    memset(&names, 0, sizeof(names));
    if (ioctl(fd, XCPM_GET_QOS_NAMES, &names) != 0) {
        perror("GET_QOS_NAMES");
        return 1;
    }
    printf("QoS names: nqos=%u\n", names.nqos);

    xcpm_qos_times_t a, b;
    memset(&a, 0, sizeof(a));
    memset(&b, 0, sizeof(b));
    ioctl(fd, XCPM_GET_QOS_TIMES, &a);
    usleep(200000);
    ioctl(fd, XCPM_GET_QOS_TIMES, &b);

    printf("QoS times: ncpus=%u nqos=%u\n", b.ncpus, b.nqos);
    for (uint32_t c = 0; c < b.ncpus && c < 16; c++) {
        double weighted0 = 0, total0 = 0;
        double weightedC = 0, totalC = 0;
        for (uint32_t q = 0; q < b.nqos && q < names.nqos; q++) {
            uint64_t dt = (b.time[q][c] >= a.time[q][c]) ? (b.time[q][c] - a.time[q][c]) : 0;
            if (dt == 0) continue;
            weighted0 += (double)mhz_for_scale(&table, names.scales[q][0]) * (double)dt;
            total0 += (double)dt;
            weightedC += (double)mhz_for_scale(&table, names.scales[q][c]) * (double)dt;
            totalC += (double)dt;
        }
        printf("Core %2u: scale[0]_avg=%.0f scale[core]_avg=%.0f scales:",
               c,
               total0 > 0 ? weighted0 / total0 : 0,
               totalC > 0 ? weightedC / totalC : 0);
        for (uint32_t q = 0; q < b.nqos && q < 4; q++) {
            printf(" q%u=%u/%u", q, names.scales[q][c], names.min_index[q]);
        }
        printf("\n");
    }

    close(fd);
    return 0;
}