#include "smc.h"
#include <IOKit/IOKitLib.h>
#include <string.h>

enum { kSMCGetKeyFromIndex = 8, kSMCHandleYPCEvent = 2, kSMCReadKey = 5, kSMCWriteKey = 6, kSMCGetKeyInfo = 9 };

typedef struct { char major, minor, build, reserved; uint16_t release; } SMCVers;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { uint32_t dataSize, dataType; uint8_t dataAttributes; } SMCKeyInfo;
typedef struct {
    uint32_t key;
    SMCVers vers;
    SMCPLimit pLimitData;
    SMCKeyInfo keyInfo;
    uint8_t result, status, data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCKeyData;

static io_connect_t conn = 0;

static uint32_t fourcc(const char *s) {
    return ((uint32_t)s[0] << 24) | ((uint32_t)s[1] << 16) | ((uint32_t)s[2] << 8) | (uint32_t)s[3];
}

int smc_open(void) {
    if (conn) return 0;
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc) return -1;
    kern_return_t r = IOServiceOpen(svc, mach_task_self(), 0, &conn);
    IOObjectRelease(svc);
    return r;
}

void smc_close(void) {
    if (conn) { IOServiceClose(conn); conn = 0; }
}

static kern_return_t call(SMCKeyData *in, SMCKeyData *out) {
    size_t outSize = sizeof(SMCKeyData);
    return IOConnectCallStructMethod(conn, kSMCHandleYPCEvent, in, sizeof(SMCKeyData), out, &outSize);
}

static int key_info(const char *key, SMCKeyInfo *info) {
    SMCKeyData in = {0}, out = {0};
    in.key = fourcc(key);
    in.data8 = kSMCGetKeyInfo;
    kern_return_t r = call(&in, &out);
    if (r != KERN_SUCCESS) return r;
    if (out.result != 0) return out.result;
    *info = out.keyInfo;
    return 0;
}

int smc_read_key(const char *key, uint8_t buf[32], uint32_t *size, uint32_t *type) {
    if (smc_open() != 0) return -1;
    SMCKeyInfo info;
    int r = key_info(key, &info);
    if (r) return r;
    SMCKeyData in = {0}, out = {0};
    in.key = fourcc(key);
    in.keyInfo.dataSize = info.dataSize;
    in.data8 = kSMCReadKey;
    r = call(&in, &out);
    if (r != KERN_SUCCESS) return r;
    if (out.result != 0) return out.result;
    *size = info.dataSize > 32 ? 32 : info.dataSize;
    *type = info.dataType;
    memcpy(buf, out.bytes, *size);
    return 0;
}

int smc_write_key(const char *key, const uint8_t *bytes, uint32_t size) {
    if (smc_open() != 0) return -1;
    SMCKeyInfo info;
    int r = key_info(key, &info);
    if (r) return r;
    if (size != info.dataSize || size > 32) return -2;
    SMCKeyData in = {0}, out = {0};
    in.key = fourcc(key);
    in.keyInfo.dataSize = size;
    in.data8 = kSMCWriteKey;
    memcpy(in.bytes, bytes, size);
    r = call(&in, &out);
    if (r != KERN_SUCCESS) return r;
    return out.result;
}

int smc_key_at_index(uint32_t index, char out[5]) {
    if (smc_open() != 0) return -1;
    SMCKeyData in = {0}, o = {0};
    in.data8 = kSMCGetKeyFromIndex;
    in.data32 = index;
    kern_return_t r = call(&in, &o);
    if (r != KERN_SUCCESS) return r;
    if (o.result != 0) return o.result;
    out[0] = o.key >> 24; out[1] = o.key >> 16; out[2] = o.key >> 8; out[3] = o.key; out[4] = 0;
    return 0;
}
