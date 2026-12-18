#ifndef ELSEPIN_ROUTE_INDEX_H
#define ELSEPIN_ROUTE_INDEX_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    EP_ROUTE_OK = 0,
    EP_ROUTE_NO_MATCH = 1,
    EP_ROUTE_INVALID_ARGUMENT = 2,
    EP_ROUTE_PANIC = 3
};

#define EP_ROUTE_MAX_VERTICES 100000

typedef struct EPRouteIndex EPRouteIndex;

typedef struct {
    double longitude_degrees;
    double mercator_y;
    double cumulative_metres;
} EPRouteVertex;

typedef struct {
    double metres;
    size_t segment_index; /* Original, one-based route segment end index. */
} EPNearestResult;

/*
 * Borrows vertices only during this call; the returned index owns its data.
 *
 * Requirements:
 * - count is 2...EP_ROUTE_MAX_VERTICES;
 * - vertices points to count initialized, suitably aligned elements;
 * - out_index is valid, aligned and does not alias vertices;
 * - all fields are finite;
 * - longitude is within [-180, 180];
 * - Mercator Y is within [-(pi + 1e-8), pi + 1e-8];
 * - cumulative metres starts at zero and strictly increases.
 *
 * On failure, *out_index is NULL when out_index itself is valid.
 * Every successful handle must be destroyed exactly once.
 */
int32_t ep_index_create(
    const EPRouteVertex *vertices,
    size_t count,
    EPRouteIndex **out_index);

/*
 * Performs one allocation-free query on an immutable index.
 *
 * index must be a live handle returned by ep_index_create.
 * out_result must be valid/aligned and must not alias index storage.
 * latitude/longitude/preferred_metres must be finite.
 * latitude is within [-90, 90]; longitude is within [-180, 180].
 * has_range is exactly 0 or 1.
 * When has_range is 1, finite lower_metres <= upper_metres is required.
 * When has_range is 0, lower_metres and upper_metres are ignored.
 *
 * Returns EP_ROUTE_NO_MATCH if the distance window excludes the route.
 * On failure/no-match, a valid out_result is reset to {0, 0}.
 *
 * Concurrent queries are allowed while the owner keeps the handle alive.
 * Destruction must never overlap a query.
 */
int32_t ep_index_nearest(
    const EPRouteIndex *index,
    double latitude,
    double longitude,
    double preferred_metres,
    int32_t has_range,
    double lower_metres,
    double upper_metres,
    EPNearestResult *out_result);

/*
 * NULL is a successful no-op. A non-NULL argument must be a live handle
 * returned by ep_index_create and must not have been destroyed before.
 * No query may still be using the handle.
 */
int32_t ep_index_destroy(EPRouteIndex *index);

/* Local cell coordinates in millionths of a degree, horizontal scale in
 * metres per millionth of a degree, and travel vector (dx, dy) in metres. */
typedef struct {
    double x;
    double y;
    double x_scale;
    double dx;
    double dy;
} EPRoadQuery;

/* Match 1...64 samples against 1...10000 ELSPRD01 records from ONE cell.
 * records points to byte_count readable bytes in 12-byte increments.
 * queries and speeds are aligned arrays of query_count elements. Inputs
 * and output must be disjoint and remain live until this call returns.
 * On EP_ROUTE_OK, each result is a limit in hundredths of a km/h, or zero
 * for an unknown/ambiguous sample. Errors leave the output untouched. */
int32_t ep_road_match(const uint8_t *records, size_t byte_count,
                      const EPRoadQuery *queries, size_t query_count,
                      uint16_t *speeds);

/* Device link keys are 32 bytes each and are copied synchronously. */
int32_t ep_phone_link_start(const uint8_t *secret, const uint8_t *client_public);
uint64_t ep_phone_link_begin(void);
void ep_phone_link_end(uint64_t owner);
void ep_phone_link_stop(void);

#ifdef __cplusplus
}
#endif

#endif
