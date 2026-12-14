//! Bounded, allocation-free matching of a batch of samples from one ELSPRD01
//! cell. The map and queries are borrowed only for the duration of the call.
use crate::{EP_ROUTE_INVALID_ARGUMENT, EP_ROUTE_OK, aligned_nonnull, ffi_status};
use std::{ptr, slice};

const BATCH: usize = u64::BITS as usize;
const RECORD: usize = 12;
const Y_SCALE: f64 = 0.111195;
const HEADING: f64 = 0.88302222; // cos²(20 degrees), identical to the Swift reference
const BIN_COUNT: usize = 40; // 5,000 millionths of a degree, 128 per bin

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct EPRoadQuery {
    x: f64,
    y: f64,
    x_scale: f64,
    dx: f64,
    dy: f64,
}

impl EPRoadQuery {
    fn valid(self) -> bool {
        // Allow sub-microdegree roundoff at either edge of a cell.
        (-0.001..=5000.001).contains(&self.x)
            && (-0.001..=5000.001).contains(&self.y)
            && (0.009..=0.112).contains(&self.x_scale)
            && self.dx.is_finite()
            && self.dy.is_finite()
    }
}

struct Road<'a> {
    x: i32,
    y: i32,
    end_x: i32,
    end_y: i32,
    speeds: &'a [u8],
}

impl<'a> Road<'a> {
    fn read(bytes: &'a [u8]) -> Self {
        let coordinate = |i: usize| i16::from_le_bytes([bytes[i], bytes[i + 1]]) as i32;
        Self {
            x: coordinate(0),
            y: coordinate(2),
            end_x: coordinate(4),
            end_y: coordinate(6),
            speeds: &bytes[8..],
        }
    }

    fn speed(&self, q: EPRoadQuery) -> Option<u16> {
        let u = f64::from(self.end_x - self.x) * q.x_scale;
        let v = f64::from(self.end_y - self.y) * Y_SCALE;
        let length2 = u * u + v * v;
        let dot = u * q.dx + v * q.dy;
        let baseline = (q.dx * q.dx + q.dy * q.dy) * HEADING;
        if length2 <= 0.25 || dot * dot < length2 * baseline {
            return None;
        }
        let x = (q.x - f64::from(self.x)) * q.x_scale;
        let y = (q.y - f64::from(self.y)) * Y_SCALE;
        let t = (x * u + y * v) / length2;
        let cross = x * v - y * u;
        if !(0.0..=1.0).contains(&t) || cross * cross > 49.0 * length2 {
            return None;
        }
        let i = if dot > 0.0 { 0 } else { 2 };
        Some(u16::from_le_bytes([self.speeds[i], self.speeds[i + 1]]))
    }
}

// Each bit is a sample. A prefix table selects every sample inside a road's
// padded bounding box in four lookups. Clamp outlying road endpoints to the
// border bins: over-inclusion is safe because the exact test still follows.
fn bin(value: i32) -> usize {
    ((value >> 7).clamp(0, BIN_COUNT as i32 - 1) + 1) as usize
}

type Prefix = [u64; BIN_COUNT + 1];

fn within(prefix: &Prefix, a: i32, b: i32, margin: i32) -> u64 {
    prefix[bin(a.max(b) + margin)] & !prefix[bin(a.min(b) - margin) - 1]
}

fn match_cell(records: &[u8], queries: &[EPRoadQuery]) -> [u16; BATCH] {
    let mut speeds = [0u16; BATCH];
    let mut active = u64::MAX >> (BATCH - queries.len());
    let mut xs = [0u64; BIN_COUNT + 1];
    let mut ys = [0u64; BIN_COUNT + 1];
    let mut min_scale = Y_SCALE;
    for (i, q) in queries.iter().enumerate() {
        xs[bin(q.x as i32)] |= 1 << i;
        ys[bin(q.y as i32)] |= 1 << i;
        min_scale = min_scale.min(q.x_scale);
    }
    for i in 1..=BIN_COUNT {
        xs[i] |= xs[i - 1];
        ys[i] |= ys[i - 1];
    }
    // Every point within 7 m projects into this expanded box, including
    // at high latitudes. The extra unit covers rounding to integer bins.
    let x_pad = (7.0 / min_scale).ceil() as i32 + 1;
    let y_pad = (7.0 / Y_SCALE).ceil() as i32 + 1;
    for bytes in records.chunks_exact(RECORD) {
        let road = Road::read(bytes);
        let mut candidates = active
            & within(&xs, road.x, road.end_x, x_pad)
            & within(&ys, road.y, road.end_y, y_pad);
        while candidates != 0 {
            let i = candidates.trailing_zeros() as usize;
            candidates &= candidates - 1;
            if let Some(speed) = road.speed(queries[i]) {
                if !(300..=25_000).contains(&speed) || (speeds[i] != 0 && speeds[i] != speed) {
                    // A conflicting or untagged parallel road vetoes this sample.
                    speeds[i] = 0;
                    active &= !(1 << i);
                    if active == 0 {
                        break;
                    }
                } else {
                    speeds[i] = speed;
                }
            }
        }
        if active == 0 {
            break;
        }
    }
    speeds
}

/// # Safety
/// The caller supplies live, disjoint buffers. The first two contain
/// initialized records and queries. The last is writable for query_count
/// results. No pointer is retained and errors do not publish partial results.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ep_road_match(
    records: *const u8,
    byte_count: usize,
    queries: *const EPRoadQuery,
    query_count: usize,
    speeds: *mut u16,
) -> i32 {
    if records.is_null()
        || !(RECORD..=10_000 * RECORD).contains(&byte_count)
        || byte_count % RECORD != 0
        || !aligned_nonnull(queries)
        || !aligned_nonnull(speeds)
        || !(1..=BATCH).contains(&query_count)
    {
        return EP_ROUTE_INVALID_ARGUMENT;
    }
    ffi_status(|| {
        // SAFETY: Extents are checked before either slice is formed. The C
        // contract guarantees initialized, readable inputs for these extents.
        let records = unsafe { slice::from_raw_parts(records, byte_count) };
        let queries = unsafe { slice::from_raw_parts(queries, query_count) };
        if !queries.iter().all(|q| q.valid()) {
            return EP_ROUTE_INVALID_ARGUMENT;
        }
        let result = match_cell(records, queries);
        // SAFETY: query_count <= BATCH, speeds is checked and the caller's
        // writable result array is disjoint from our temporary stack array.
        unsafe { ptr::copy_nonoverlapping(result.as_ptr(), speeds, query_count) };
        EP_ROUTE_OK
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn record(points: [i16; 4], speeds: [u16; 2]) -> Vec<u8> {
        points
            .into_iter()
            .flat_map(i16::to_le_bytes)
            .chain(speeds.into_iter().flat_map(u16::to_le_bytes))
            .collect()
    }

    fn query() -> EPRoadQuery {
        EPRoadQuery {
            x: 1600.0,
            y: 2100.0,
            x_scale: Y_SCALE,
            dx: 10.0,
            dy: 0.0,
        }
    }

    #[test]
    fn ffi_rejects_invalid_extents_and_coordinates_without_publishing() {
        let bytes = record([0, 2100, 5000, 2100], [5555, 6437]);
        let mut sentinel = 1111;
        let rejected = EP_ROUTE_INVALID_ARGUMENT;
        // SAFETY: All accessed inputs are initialized and disjoint. Invalid
        // extents, non-finite fields and null arguments must fail before use.
        unsafe {
            for size in [0, 11, 13, 120_012, usize::MAX] {
                assert_eq!(
                    ep_road_match(bytes.as_ptr(), size, &query(), 1, &mut sentinel),
                    rejected
                );
            }
            for count in [0, 65, usize::MAX] {
                assert_eq!(
                    ep_road_match(bytes.as_ptr(), RECORD, &query(), count, &mut sentinel),
                    rejected
                );
            }
            assert_eq!(
                ep_road_match(ptr::null(), RECORD, &query(), 1, &mut sentinel),
                rejected
            );
            assert_eq!(
                ep_road_match(bytes.as_ptr(), RECORD, ptr::null(), 1, &mut sentinel),
                rejected
            );
            assert_eq!(
                ep_road_match(bytes.as_ptr(), RECORD, &query(), 1, ptr::null_mut()),
                rejected
            );
            for bad in [
                EPRoadQuery {
                    x: f64::NAN,
                    ..query()
                },
                EPRoadQuery { y: -3.0, ..query() },
                EPRoadQuery {
                    x_scale: 0.0,
                    ..query()
                },
                EPRoadQuery {
                    dy: f64::INFINITY,
                    ..query()
                },
            ] {
                assert_eq!(
                    ep_road_match(bytes.as_ptr(), RECORD, &bad, 1, &mut sentinel),
                    rejected
                );
            }
        }
        assert_eq!(sentinel, 1111);
    }

    #[test]
    fn directional_limits_at_batch_edges_and_conflicting_parallel_roads() {
        let mut bytes = record([0, 2100, 5000, 2100], [4023, 6437]);
        let mut q = [query(); BATCH];
        q[BATCH - 1].dx = -10.0;
        q[1].y += 63.0; // 7.005 m
        q[2].y += 62.0;
        q[3].dx = 0.0;
        q[3].dy = 10.0;
        q[4].x_scale = 0.010;
        q[4].dx = 0.0;
        q[4].dy = 10.0;
        q[4].x = 1800.0;
        let mut out = [0; BATCH];
        // SAFETY: the query and output buffers have exactly BATCH elements.
        let status = unsafe {
            ep_road_match(
                bytes.as_ptr(),
                bytes.len(),
                q.as_ptr(),
                q.len(),
                out.as_mut_ptr(),
            )
        };
        assert_eq!(status, EP_ROUTE_OK);
        assert_eq!(&out[..5], &[4023, 0, 4023, 0, 0]);
        assert_eq!(out[BATCH - 1], 6437);

        // The high-latitude margin must include a road 699 local units away.
        bytes.extend(record([2499, 0, 2499, 5000], [3500, 4700]));
        bytes.extend(record([0, 2100, 5000, 2100], [0, 6437]));
        bytes.extend(record([0, 2100, 5000, 2100], [4023, 6437]));
        let out = match_cell(&bytes, &q);
        assert_eq!(out[0], 0);
        assert_eq!(out[4], 3500);
        assert_eq!(out[BATCH - 1], 6437);
        bytes.extend(record([0, 2100, 5000, 2100], [4023, 7777]));
        assert_eq!(match_cell(&bytes, &q)[BATCH - 1], 0);
    }

    #[test]
    fn indexed_matches_brute_force_for_random_segments_and_latitudes() {
        let mut state = 0xabcdefu64;
        let mut random = |bound: i32| -> i32 {
            state = state.wrapping_mul(6364136223846793005).wrapping_add(1);
            ((state >> 32) % bound as u64) as i32
        };
        for count in 1..=BATCH {
            let mut q = Vec::new();
            let mut bytes = Vec::new();
            for _ in 0..count {
                let query = EPRoadQuery {
                    x: f64::from(random(50_001)) / 10.0,
                    y: f64::from(random(50_001)) / 10.0,
                    x_scale: f64::from(10 + random(102)) / 1000.0,
                    dx: f64::from(random(21) - 10),
                    dy: f64::from(random(21) - 10),
                };
                q.push(query);
                let a = query.x as i16;
                let b = query.y as i16;
                let u = (10.0 * query.dx) as i16;
                let v = (10.0 * query.dy) as i16;
                bytes.extend(record([a - u, b - v, a + u, b + v], [3500, 4023]));
                for _ in 0..3 {
                    bytes.extend(record(
                        std::array::from_fn(|_| (random(10_000) - 2500) as i16),
                        [5000, 0],
                    ));
                }
            }
            let actual = match_cell(&bytes, &q);
            for (i, &probe) in q.iter().enumerate() {
                let mut expected = 0;
                for seg in bytes.chunks_exact(RECORD) {
                    if let Some(value) = Road::read(seg).speed(probe) {
                        if !(300..=25_000).contains(&value) || (expected != 0 && value != expected)
                        {
                            expected = 0;
                            break;
                        }
                        expected = value;
                    }
                }
                assert_eq!(actual[i], expected);
            }
        }
    }
}
