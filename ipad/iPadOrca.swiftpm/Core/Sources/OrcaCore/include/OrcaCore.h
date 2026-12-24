#pragma once
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// All dimensions in mm. One flat triangle soup, three vertices per face.
// The caller supplies XYZ relative to the minimum corner of the model.
typedef struct { float x, y, z; } OCVertex;
typedef struct {
    double height, first_height, min_height, max_height;
    double outer_width, inner_width, first_width;
    int32_t walls;
    bool precise_z_height;
    bool precise_outer_wall, inner_outer_sequence;
    uint8_t gyroid_percent; // 0 disables only sparse infill.
    bool solid_shells;
} OCSettings;

typedef struct { float x, y; } OCPoint;
typedef struct {
    const OCPoint *points;
    int32_t count;
    // Closed: 0 contour, 1 outer wall, 2 inner wall.
    // Explicit polylines: 3 Gyroid, 4 bottom, 5 top, 6 internal solid, 7 internal bridge.
    // Concentric solid paths repeat the start as the final point.
    int32_t kind;
} OCPath;
typedef struct {
    double slice_z, print_z, area;
    int32_t path_count;
    // Estimates from closed wall centerlines only. No contours or travel.
    double wall_length_mm, wall_volume_mm3;
} OCLayer;

// Order 1..8 reversible open paths from start. Supply two endpoints per
// path and room for count steps. On failure, leave the output unchanged.
typedef struct { int32_t index; bool reversed; } OCStep;
bool oc_chain(const OCPoint *endpoints, int32_t count, OCPoint start, OCStep *steps);

// Include the final link to target. Exact through 8 reversible paths,
// nearest-next from both ends for 9..64. Same buffer contract as oc_chain.
bool oc_chain_toward(const OCPoint *endpoints, int32_t count, OCPoint start, OCPoint target, OCStep *steps);

typedef struct OCResult OCResult;
typedef bool (*OCCancel)(void);
// Synchronous. A null result sets *error to a static UTF-8 diagnostic.
// The cancellation callback runs on the calling thread, never after return.
OCResult *oc_slice(const OCVertex *vertices, int32_t count, OCSettings settings,
                   OCCancel cancelled, const char **error);
// Read-only. Path points remain valid until oc_destroy.
int32_t oc_count(const OCResult *result);
OCLayer oc_layer(const OCResult *result, int32_t layer);
// Estimated model material for a path kind (1..7). Returns -1 for invalid
// queries, including non-material contours. Travel never enters this sum.
double oc_volume_mm3(const OCResult *result, int32_t layer, int32_t kind);
OCPath oc_path(const OCResult *result, int32_t layer, int32_t path);
void oc_destroy(OCResult *result);

#ifdef __cplusplus
}
#endif
