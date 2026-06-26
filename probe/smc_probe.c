#define CMD_TOOL_BUILD 1
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_BYTES 5
#define SMC_CMD_READ_KEYINFO 9

typedef unsigned char SMCBytes_t[32];
typedef char UInt32Char_t[5];

typedef struct {
    UInt32 dataSize;
    UInt32 dataType;
    char dataAttributes;
} SMCKeyData_keyInfo_t;

typedef struct {
    UInt32 key;
    SMCKeyData_keyInfo_t keyInfo;
    char result;
    char status;
    char data8;
    UInt32 data32;
    SMCBytes_t bytes;
} SMCKeyData_t;

typedef struct {
    UInt32Char_t key;
    UInt32 dataSize;
    UInt32Char_t dataType;
    SMCBytes_t bytes;
} SMCVal_t;

static UInt32 str_to_key(const char *key) {
    return ((UInt32)(unsigned char)key[0] << 24) |
           ((UInt32)(unsigned char)key[1] << 16) |
           ((UInt32)(unsigned char)key[2] << 8) |
           (UInt32)(unsigned char)key[3];
}

static void key_to_str(UInt32 key, char out[5]) {
    out[0] = (char)(key >> 24);
    out[1] = (char)(key >> 16);
    out[2] = (char)(key >> 8);
    out[3] = (char)key;
    out[4] = '\0';
}

static kern_return_t smc_call(io_connect_t conn, SMCKeyData_t *in, SMCKeyData_t *out) {
    size_t in_size = sizeof(SMCKeyData_t);
    size_t out_size = sizeof(SMCKeyData_t);
    return IOConnectCallStructMethod(conn, KERNEL_INDEX_SMC, in, in_size, out, &out_size);
}

static kern_return_t smc_read(io_connect_t conn, const char *key, SMCVal_t *val) {
    SMCKeyData_t input;
    SMCKeyData_t output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    memset(val, 0, sizeof(*val));

    input.key = str_to_key(key);
    input.data8 = SMC_CMD_READ_KEYINFO;
    kern_return_t result = smc_call(conn, &input, &output);
    if (result != KERN_SUCCESS) return result;

    SMCKeyData_keyInfo_t keyInfo = output.keyInfo;
    val->dataSize = keyInfo.dataSize;
    key_to_str(keyInfo.dataType, val->dataType);
    strncpy(val->key, key, 4);

    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.key = str_to_key(key);
    input.data8 = SMC_CMD_READ_BYTES;
    input.keyInfo = keyInfo;
    result = smc_call(conn, &input, &output);
    if (result != KERN_SUCCESS) return result;

    memcpy(val->bytes, output.bytes, sizeof(output.bytes));
    return KERN_SUCCESS;
}

static double decode_sp78(const SMCVal_t *val) {
    if (val->dataSize != 2) return -1;
    int16_t raw = (int16_t)(((val->bytes[0] << 8) | val->bytes[1]));
    return raw / 256.0;
}

static double decode_value(const SMCVal_t *val) {
    if (strcmp(val->dataType, "sp78") == 0) return decode_sp78(val);
    if (strcmp(val->dataType, "sp87") == 0) {
        int16_t raw = (int16_t)(((val->bytes[0] << 8) | val->bytes[1]));
        return raw / 128.0;
    }
    if (strcmp(val->dataType, "fpe2") == 0) {
        uint16_t raw = (uint16_t)(((val->bytes[0] << 8) | val->bytes[1]));
        return raw / 4.0;
    }
    if (strcmp(val->dataType, "ui16") == 0) {
        return (double)((val->bytes[0] << 8) | val->bytes[1]);
    }
    return -1;
}

static void read_key(io_connect_t conn, const char *key) {
    SMCVal_t val;
    kern_return_t result = smc_read(conn, key, &val);
    if (result != KERN_SUCCESS) {
        printf("%s: unavailable (0x%x)\n", key, result);
        return;
    }
    printf("%s type=%.4s size=%u value=%.1f\n", key, val.dataType, val.dataSize, decode_value(&val));
}

int main(void) {
    io_connect_t conn = 0;
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) {
        fprintf(stderr, "AppleSMC not found\n");
        return 1;
    }
    kern_return_t open_result = IOServiceOpen(service, mach_task_self(), 0, &conn);
    if (open_result != KERN_SUCCESS) {
        fprintf(stderr, "IOServiceOpen failed: 0x%x\n", open_result);
        return 1;
    }
    printf("AppleSMC opened OK\n");
    IOObjectRelease(service);

    SMCVal_t val;
    if (smc_read(conn, "#KEY", &val) == KERN_SUCCESS) {
        uint32_t total = (val.bytes[0] << 24) | (val.bytes[1] << 16) | (val.bytes[2] << 8) | val.bytes[3];
        printf("Total SMC keys: %u\n", total);
        for (uint32_t i = 0; i < total; i++) {
            SMCKeyData_t input;
            SMCKeyData_t output;
            memset(&input, 0, sizeof(input));
            memset(&output, 0, sizeof(output));
            input.data8 = 8; /* SMC_CMD_READ_INDEX */
            input.data32 = i;
            if (smc_call(conn, &input, &output) != KERN_SUCCESS) continue;
            char key[5];
            key_to_str(output.key, key);
            if (key[0] != 'T' && key[0] != 'F') continue;
            read_key(conn, key);
        }
    } else {
        printf("#KEY unavailable\n");
    }

    IOServiceClose(conn);
    return 0;
}