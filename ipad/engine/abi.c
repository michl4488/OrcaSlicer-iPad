// Compile with clang -ffreestanding for the iOS device target without linking.
// Keep the boundary imported into Swift a plain C interface.
#include "OrcaCore.h"
#include <stddef.h>

#if !defined(__arm64__) || !defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
#error Expected the arm64 iPhoneOS target
#endif

_Static_assert(sizeof(OCVertex) == 12, "Unexpected vertex size");
_Static_assert(sizeof(OCStep) == 8 && offsetof(OCStep, reversed) == 4, "Changed step layout");
_Static_assert(sizeof(OCSettings) == 72 && offsetof(OCSettings, solid_shells) == 64, "Changed settings layout");
_Static_assert(sizeof(OCPath) == 16 && offsetof(OCPath, count) == 8, "Changed path layout");
_Static_assert(sizeof(OCLayer) == 48 && offsetof(OCLayer, wall_length_mm) == 32, "Changed layer layout");

OCLayer read_first_layer(const OCVertex *mesh, int32_t count, OCSettings settings, const char **error)
{
    OCResult *result = oc_slice(mesh, count, settings, NULL, error);
    OCLayer layer = oc_layer(result, 0);
    oc_destroy(result);
    return layer;
}
