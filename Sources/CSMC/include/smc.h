#ifndef CSMC_H
#define CSMC_H
#include <stdint.h>

/// Opens a connection to AppleSMC. Returns 0 on success (kIOReturnSuccess).
int smc_open(void);
void smc_close(void);

/// Reads a 4-char key. On success fills `out` (32 bytes max), `size` and `type` (4-char code). Returns 0 on success.
int smc_read_key(const char *key, uint8_t out[32], uint32_t *size, uint32_t *type);

/// Writes `size` bytes to a key. Requires root. Returns 0 on success.
int smc_write_key(const char *key, const uint8_t *bytes, uint32_t size);

/// Returns the key name at index into out (5 bytes incl NUL). Returns 0 on success.
int smc_key_at_index(uint32_t index, char out[5]);

#endif
