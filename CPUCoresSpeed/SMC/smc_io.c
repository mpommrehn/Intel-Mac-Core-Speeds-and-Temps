#include "smc_types.h"

#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <string.h>

#define KEY_INFO_CACHE_SIZE 64

static struct {
    UInt32 key;
    SMCKeyData_keyInfo_t keyInfo;
} g_smc_key_cache[KEY_INFO_CACHE_SIZE];

static int g_smc_key_cache_count = 0;

static UInt32 smc_strtoul(const char *str, int size, int base) {
    UInt32 total = 0;
    for (int i = 0; i < size; i++) {
        if (base == 16) {
            total += (UInt32)(unsigned char)str[i] << ((size - 1 - i) * 8);
        } else {
            total += ((UInt32)(unsigned char)str[i]) << ((size - 1 - i) * 8);
        }
    }
    return total;
}

static void smc_ultostr(char *str, UInt32 val) {
    str[0] = '\0';
    sprintf(str, "%c%c%c%c",
            (unsigned int)val >> 24,
            (unsigned int)val >> 16,
            (unsigned int)val >> 8,
            (unsigned int)val);
}

kern_return_t SMCCall2(int index, SMCKeyData_t *inputStructure, SMCKeyData_t *outputStructure, io_connect_t conn) {
    size_t structureInputSize = sizeof(SMCKeyData_t);
    size_t structureOutputSize = sizeof(SMCKeyData_t);
    return IOConnectCallStructMethod(conn, index, inputStructure, structureInputSize, outputStructure, &structureOutputSize);
}

kern_return_t SMCOpen(io_connect_t *conn) {
    io_iterator_t iterator;
    io_object_t device;

    CFMutableDictionaryRef matchingDictionary = IOServiceMatching("AppleSMC");
    kern_return_t result = IOServiceGetMatchingServices(kIOMainPortDefault, matchingDictionary, &iterator);
    if (result != KERN_SUCCESS) {
        return result;
    }

    device = IOIteratorNext(iterator);
    IOObjectRelease(iterator);
    if (device == 0) {
        return KERN_FAILURE;
    }

    result = IOServiceOpen(device, mach_task_self(), 0, conn);
    IOObjectRelease(device);
    return result;
}

kern_return_t SMCClose(io_connect_t conn) {
    return IOServiceClose(conn);
}

static kern_return_t SMCGetKeyInfo(UInt32 key, SMCKeyData_keyInfo_t *keyInfo, io_connect_t conn) {
    for (int i = 0; i < g_smc_key_cache_count; i++) {
        if (key == g_smc_key_cache[i].key) {
            *keyInfo = g_smc_key_cache[i].keyInfo;
            return KERN_SUCCESS;
        }
    }

    SMCKeyData_t inputStructure;
    SMCKeyData_t outputStructure;
    memset(&inputStructure, 0, sizeof(inputStructure));
    memset(&outputStructure, 0, sizeof(outputStructure));

    inputStructure.key = key;
    inputStructure.data8 = SMC_CMD_READ_KEYINFO;

    kern_return_t result = SMCCall2(KERNEL_INDEX_SMC, &inputStructure, &outputStructure, conn);
    if (result == KERN_SUCCESS) {
        *keyInfo = outputStructure.keyInfo;
        if (g_smc_key_cache_count < KEY_INFO_CACHE_SIZE) {
            g_smc_key_cache[g_smc_key_cache_count].key = key;
            g_smc_key_cache[g_smc_key_cache_count].keyInfo = outputStructure.keyInfo;
            g_smc_key_cache_count++;
        }
    }
    return result;
}

kern_return_t SMCReadKey2(UInt32Char_t key, SMCVal_t *val, io_connect_t conn) {
    SMCKeyData_t inputStructure;
    SMCKeyData_t outputStructure;

    memset(&inputStructure, 0, sizeof(SMCKeyData_t));
    memset(&outputStructure, 0, sizeof(SMCKeyData_t));
    memset(val, 0, sizeof(SMCVal_t));

    inputStructure.key = smc_strtoul(key, 4, 16);
    snprintf(val->key, sizeof(val->key), "%s", key);

    kern_return_t result = SMCGetKeyInfo(inputStructure.key, &outputStructure.keyInfo, conn);
    if (result != KERN_SUCCESS) {
        return result;
    }

    val->dataSize = outputStructure.keyInfo.dataSize;
    smc_ultostr(val->dataType, outputStructure.keyInfo.dataType);
    inputStructure.keyInfo.dataSize = val->dataSize;
    inputStructure.data8 = SMC_CMD_READ_BYTES;

    result = SMCCall2(KERNEL_INDEX_SMC, &inputStructure, &outputStructure, conn);
    if (result != KERN_SUCCESS) {
        return result;
    }

    memcpy(val->bytes, outputStructure.bytes, sizeof(outputStructure.bytes));
    return KERN_SUCCESS;
}