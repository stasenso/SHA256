#ifndef SHA_256_H
#define SHA_256_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum { SHA256_BLOCK_SIZE = 64, SHA256_DIGEST_SIZE = 32 };

/* The caller owns this storage. Initialize it before use and let the API manage its fields. */
typedef struct Sha256Context {
    uint32_t state[8];
    uint64_t total_bytes;
    uint8_t tail[SHA256_BLOCK_SIZE];
} Sha256Context;

/* Each function returns 0 on success or 1 for invalid arguments. */
int Sha256Init(Sha256Context *context);

/* Input may be null for an empty update. The context and input must not overlap. */
int Sha256Update(Sha256Context *context, const void *input, uint64_t size);

/* Writes the digest in standard byte order. Call Init before reusing the context.
 * The context and digest must not overlap. */
int Sha256Final(Sha256Context *context, uint8_t digest[SHA256_DIGEST_SIZE]);

#ifdef __cplusplus
}
#endif

#endif
