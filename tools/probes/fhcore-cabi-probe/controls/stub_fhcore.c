/* Test-only stub of the libfhcore C ABI, for the probe's negative controls.
 *
 * This is NOT part of the implementation and is never loaded by the supported
 * package. It exists so a control can isolate one failure at a time: it exports
 * every symbol the probe resolves and reports a configurable ABI/engine
 * identity, so "wrong ABI" can fail without "missing symbols" also failing.
 *
 * Build (macOS):  cc -dynamiclib -o libfhcore-abi03.dylib stub_fhcore.c \
 *                     -DSTUB_ABI_MINOR=3
 * Build (Linux):  cc -shared -fPIC -o libfhcore-abi03.so stub_fhcore.c \
 *                     -DSTUB_ABI_MINOR=3
 *
 * SPDX-License-Identifier: MPL-2.0 */

#include <stddef.h>
#include <stdint.h>

#ifndef STUB_ABI_MAJOR
#define STUB_ABI_MAJOR 0
#endif
#ifndef STUB_ABI_MINOR
#define STUB_ABI_MINOR 4
#endif
#ifndef STUB_ENGINE
#define STUB_ENGINE "0.4.0"
#endif

uint32_t fh_abi_major(void) { return STUB_ABI_MAJOR; }
uint32_t fh_abi_minor(void) { return STUB_ABI_MINOR; }

int32_t fh_engine_version(const uint8_t **p, size_t *n)
{
    static const char v[] = STUB_ENGINE;
    *p = (const uint8_t *)v;
    *n = sizeof(v) - 1;
    return 0;
}

int32_t fh_options_new(void **out) { *out = (void *)(intptr_t)1; return 0; }
void fh_options_free(void *o) { (void)o; }

int32_t fh_engine_new(const void *o, void **out, void **err)
{
    (void)o;
    *out = (void *)(intptr_t)1;
    *err = 0;
    return 0;
}

void fh_engine_free(void *e) { (void)e; }

int32_t fh_engine_capability_count(const void *e, int32_t kind, size_t *n)
{
    (void)e;
    (void)kind;
    *n = 0;
    return 0;
}

int32_t fh_engine_capability_at(const void *e, int32_t kind, size_t i,
                                const uint8_t **p, size_t *n)
{
    (void)e;
    (void)kind;
    (void)i;
    *p = 0;
    *n = 0;
    return 0;
}

/* Mirrors the real contract closely enough for the controls: NULL engine is
 * FH_E_NULL_ARG, an unknown container or operation is FH_E_INVALID_ARGUMENT
 * with a message, anything else is FH_OK with a non-NULL result. */
int32_t fh_verify_bytes(const void *e, int32_t op, int32_t container,
                        const uint8_t *data, size_t n,
                        void **result, void **err)
{
    (void)data;
    (void)n;
    *result = 0;
    *err = 0;
    if (!e) {
        return 1; /* FH_E_NULL_ARG */
    }
    if (container < 0 || container > 6 || op < 0 || op > 1) {
        *err = (void *)(intptr_t)1;
        return 3; /* FH_E_INVALID_ARGUMENT */
    }
    *result = (void *)(intptr_t)1;
    return 0;
}

int32_t fh_result_outcome(const void *r) { (void)r; return 0; }

int32_t fh_result_layer_status(const void *r, int32_t layer, int32_t *status,
                               const uint8_t **reason, size_t *n)
{
    (void)r;
    (void)layer;
    *status = 0;
    *reason = 0;
    *n = 0;
    return 0;
}

int32_t fh_result_selection(const void *r, int32_t field, const uint8_t **p, size_t *n)
{
    (void)r;
    (void)field;
    *p = 0;
    *n = 0;
    return 0;
}

int32_t fh_result_checksum_matches(const void *r, int32_t *tri)
{
    (void)r;
    *tri = 1;
    return 0;
}

void fh_result_free(void *r) { (void)r; }

size_t fh_result_diagnostic_count(const void *r) { (void)r; return 0; }

int32_t fh_diag_text(const void *r, size_t i, int32_t field,
                     const uint8_t **p, size_t *n)
{
    (void)r;
    (void)i;
    (void)field;
    *p = 0;
    *n = 0;
    return 4; /* FH_E_RANGE */
}

int32_t fh_diag_int(const void *r, size_t i, int32_t field, int64_t *v)
{
    (void)r;
    (void)i;
    (void)field;
    *v = -1;
    return 4; /* FH_E_RANGE */
}

int32_t fh_error_message(const void *e, const uint8_t **p, size_t *n)
{
    static const char m[] = "unknown container";
    if (!e) {
        *p = 0;
        *n = 0;
        return 0;
    }
    *p = (const uint8_t *)m;
    *n = sizeof(m) - 1;
    return 0;
}

void fh_error_free(void *e) { (void)e; }

int32_t fh_result_provenance(const void *r, int32_t field,
                             const uint8_t **p, size_t *n)
{
    (void)r;
    (void)field;
    *p = 0;
    *n = 0;
    return 4; /* FH_E_RANGE: identity-only negative stub, never operational */
}
