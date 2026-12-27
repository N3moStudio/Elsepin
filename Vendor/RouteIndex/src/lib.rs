#![deny(unsafe_op_in_unsafe_fn)]

mod phone_link;
mod road_match;

use std::f64::consts::PI;
use std::mem::forget;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr;
use std::slice;

pub const EP_ROUTE_OK: i32 = 0;
pub const EP_ROUTE_NO_MATCH: i32 = 1;
pub const EP_ROUTE_INVALID_ARGUMENT: i32 = 2;
pub const EP_ROUTE_PANIC: i32 = 3;

const MAX_VERTICES: usize = 100_000;
const LEAF_SIZE: usize = 8;
// At most one leaf per segment and fewer branches than leaves. Compact
// offsets keep the two extra distance bounds inside the 64-byte node.
const NO_CHILD: u32 = u32::MAX;
const _: () = assert!(2 * MAX_VERTICES < NO_CHILD as usize);
const TIE: f64 = 1e-12;
const MAX_LATITUDE: f64 = 85.05112878;
// Swift's decimal clamp produces a value slightly beyond exact PI.
const MAX_PROJECTED_Y: f64 = PI + 1e-8;

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct EPRouteVertex {
    pub longitude_degrees: f64,
    pub mercator_y: f64,
    pub cumulative_metres: f64,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct EPNearestResult {
    pub metres: f64,
    pub segment_index: usize,
}

#[derive(Clone, Copy)]
struct Segment {
    index: usize,
    x: f64,
    y: f64,
    dx: f64,
    dy: f64,
    start_metres: f64,
    length: f64,
}

impl Segment {
    fn min_x(self) -> f64 {
        self.x.min(self.x + self.dx)
    }

    fn max_x(self) -> f64 {
        self.x.max(self.x + self.dx)
    }

    fn min_y(self) -> f64 {
        self.y.min(self.y + self.dy)
    }

    fn max_y(self) -> f64 {
        self.y.max(self.y + self.dy)
    }

    fn center_sum(self, horizontal: bool) -> f64 {
        if horizontal {
            self.x + (self.x + self.dx)
        } else {
            self.y + (self.y + self.dy)
        }
    }
}

#[derive(Clone, Copy)]
struct Node {
    min_x: f64,
    min_y: f64,
    max_x: f64,
    max_y: f64,
    min_metres: f64,
    max_metres: f64,
    lower: u32,
    upper: u32,
    left: u32,
    right: u32,
}

impl Node {
    fn from_segment(segment: Segment, lower: usize, upper: usize) -> Self {
        Self {
            min_x: segment.min_x(),
            min_y: segment.min_y(),
            max_x: segment.max_x(),
            max_y: segment.max_y(),
            min_metres: segment.start_metres,
            max_metres: segment.start_metres + segment.length,
            lower: lower as u32,
            upper: upper as u32,
            left: NO_CHILD,
            right: NO_CHILD,
        }
    }

    fn span(self) -> std::ops::Range<usize> {
        self.lower as usize..self.upper as usize
    }

    fn from_range(segments: &[Segment], lower: usize, upper: usize) -> Self {
        let mut node = Self::from_segment(segments[lower], lower, upper);
        for &segment in &segments[lower + 1..upper] {
            node.enclose_segment(segment);
            node.enclose_metres(segment);
        }
        node
    }

    fn enclose_segment(&mut self, segment: Segment) {
        self.min_x = self.min_x.min(segment.min_x());
        self.max_x = self.max_x.max(segment.max_x());
        self.min_y = self.min_y.min(segment.min_y());
        self.max_y = self.max_y.max(segment.max_y());
    }

    fn enclose_metres(&mut self, segment: Segment) {
        self.min_metres = self.min_metres.min(segment.start_metres);
        self.max_metres = self.max_metres.max(segment.start_metres + segment.length);
    }

    fn enclose(&mut self, other: Self) {
        self.min_x = self.min_x.min(other.min_x);
        self.max_x = self.max_x.max(other.max_x);
        self.min_y = self.min_y.min(other.min_y);
        self.max_y = self.max_y.max(other.max_y);
        self.min_metres = self.min_metres.min(other.min_metres);
        self.max_metres = self.max_metres.max(other.max_metres);
    }

    fn center_sum(self, horizontal: bool) -> f64 {
        if horizontal {
            self.min_x + self.max_x
        } else {
            self.min_y + self.max_y
        }
    }

    fn distance_squared(self, x: f64, y: f64) -> f64 {
        let dx = (self.min_x - x).max(0.0_f64.max(x - self.max_x));
        let dy = (self.min_y - y).max(0.0_f64.max(y - self.max_y));
        dx * dx + dy * dy
    }
}

// Opaque to C. Fields are immutable after construction.
pub struct EPRouteIndex {
    segments: Vec<Segment>,
    nodes: Vec<Node>,
}

fn longitude_delta(value: f64) -> f64 {
    let mut result = value % 360.0;
    if result > 180.0 {
        result -= 360.0;
    }
    if result < -180.0 {
        result += 360.0;
    }
    result
}

fn mercator_y(latitude: f64) -> f64 {
    let radians = latitude.clamp(-MAX_LATITUDE, MAX_LATITUDE) * PI / 180.0;
    (PI / 4.0 + radians / 2.0).tan().ln()
}

fn vertices_valid(vertices: &[EPRouteVertex]) -> bool {
    if !(2..=MAX_VERTICES).contains(&vertices.len()) || vertices[0].cumulative_metres != 0.0 {
        return false;
    }

    for (i, vertex) in vertices.iter().enumerate() {
        if !vertex.longitude_degrees.is_finite()
            || !(-180.0..=180.0).contains(&vertex.longitude_degrees)
            || !vertex.mercator_y.is_finite()
            || vertex.mercator_y.abs() > MAX_PROJECTED_Y
            || !vertex.cumulative_metres.is_finite()
            || vertex.cumulative_metres < 0.0
            || (i > 0 && vertex.cumulative_metres <= vertices[i - 1].cumulative_metres)
        {
            return false;
        }
    }
    true
}

fn partition<F>(
    order: &mut [usize],
    lower: usize,
    upper: usize,
    node: Node,
    sorted_horizontally: Option<bool>,
    center: F,
) -> bool
where
    F: Fn(usize, bool) -> f64,
{
    let horizontal = node.max_x - node.min_x >= node.max_y - node.min_y;
    if sorted_horizontally != Some(horizontal) {
        // sort_by is stable. Partial comparison preserves equality for +/-0.
        // All centers are finite because constructor inputs are bounded.
        order[lower..upper].sort_by(|a, b| {
            center(*a, horizontal)
                .partial_cmp(&center(*b, horizontal))
                .expect("finite spatial centers")
        });
    }
    horizontal
}

fn build_segment_node(
    segments: &[Segment],
    order: &mut [usize],
    nodes: &mut Vec<Node>,
    lower: usize,
    upper: usize,
    sorted_horizontally: Option<bool>,
) -> u32 {
    let mut node = Node::from_segment(segments[order[lower]], lower, upper);
    for &segment_index in &order[lower + 1..upper] {
        node.enclose_segment(segments[segment_index]);
    }

    let index = nodes.len();
    nodes.push(node);
    if upper - lower > LEAF_SIZE {
        let horizontal = partition(
            order,
            lower,
            upper,
            node,
            sorted_horizontally,
            |i, horizontal| segments[i].center_sum(horizontal),
        );
        let middle = (lower + upper) / 2;
        node.left = build_segment_node(segments, order, nodes, lower, middle, Some(horizontal));
        node.right = build_segment_node(segments, order, nodes, middle, upper, Some(horizontal));
        // Accumulate distance bounds once per branch instead of scanning
        // every segment at every depth of a scattered route.
        let left = nodes[node.left as usize];
        let right = nodes[node.right as usize];
        node.min_metres = left.min_metres.min(right.min_metres);
        node.max_metres = left.max_metres.max(right.max_metres);
    } else {
        for &segment_index in &order[lower + 1..upper] {
            node.enclose_metres(segments[segment_index]);
        }
    }
    nodes[index] = node;
    index as u32
}

fn segment_tree(segments: &[Segment]) -> (Vec<usize>, Vec<Node>) {
    let mut order: Vec<usize> = (0..segments.len()).collect();
    let mut nodes = Vec::with_capacity((segments.len() / 2).max(1));
    build_segment_node(segments, &mut order, &mut nodes, 0, segments.len(), None);
    (order, nodes)
}

#[allow(clippy::too_many_arguments)]
fn build_block_node(
    items: &[Node],
    item_order: &mut [usize],
    order: &mut Vec<usize>,
    nodes: &mut Vec<Node>,
    lower: usize,
    upper: usize,
    sorted_horizontally: Option<bool>,
) -> u32 {
    let mut node = items[item_order[lower]];
    let mut count = node.span().len();
    for &item_index in &item_order[lower + 1..upper] {
        let item = items[item_index];
        node.enclose(item);
        count += item.span().len();
    }

    let index = nodes.len();
    nodes.push(node);
    if count > LEAF_SIZE {
        let horizontal = partition(
            item_order,
            lower,
            upper,
            node,
            sorted_horizontally,
            |i, horizontal| items[i].center_sum(horizontal),
        );
        let middle = (lower + upper) / 2;
        node.left = build_block_node(
            items,
            item_order,
            order,
            nodes,
            lower,
            middle,
            Some(horizontal),
        );
        node.right = build_block_node(
            items,
            item_order,
            order,
            nodes,
            middle,
            upper,
            Some(horizontal),
        );
    } else {
        node.lower = order.len() as u32;
        for &item_index in &item_order[lower..upper] {
            let item = items[item_index];
            order.extend(item.span());
        }
        node.upper = order.len() as u32;
    }
    nodes[index] = node;
    index as u32
}

fn block_tree(
    segments: &[Segment],
    blocks: &[Node],
    max_width: f64,
    max_height: f64,
) -> (Vec<usize>, Vec<Node>) {
    let mut items = Vec::with_capacity(blocks.len());
    for &block in blocks {
        if block.max_x - block.min_x <= max_width && block.max_y - block.min_y <= max_height {
            items.push(block);
        } else {
            for i in block.span() {
                items.push(Node::from_range(segments, i, i + 1));
            }
        }
    }

    let mut item_order: Vec<usize> = (0..items.len()).collect();
    let mut order = Vec::with_capacity(segments.len());
    let mut nodes = Vec::with_capacity(2 * blocks.len());
    build_block_node(
        &items,
        &mut item_order,
        &mut order,
        &mut nodes,
        0,
        items.len(),
        None,
    );
    (order, nodes)
}

struct Best {
    distance: f64,
    metres: f64,
    index: usize,
    radius_squared: f64,
}

impl EPRouteIndex {
    // Caller has validated the complete vertex slice.
    fn from_vertices(vertices: &[EPRouteVertex]) -> Self {
        let segments: Vec<Segment> = vertices
            .windows(2)
            .enumerate()
            .map(|(i, pair)| {
                let a = pair[0];
                let b = pair[1];
                Segment {
                    index: i + 1,
                    x: a.longitude_degrees * PI / 180.0,
                    y: a.mercator_y,
                    dx: longitude_delta(b.longitude_degrees - a.longitude_degrees) * PI / 180.0,
                    dy: b.mercator_y - a.mercator_y,
                    start_metres: a.cumulative_metres,
                    length: b.cumulative_metres - a.cumulative_metres,
                }
            })
            .collect();

        let blocks: Vec<Node> = (0..segments.len())
            .step_by(LEAF_SIZE)
            .map(|lower| {
                Node::from_range(&segments, lower, (lower + LEAF_SIZE).min(segments.len()))
            })
            .collect();

        let mut extent = blocks[0];
        for &block in &blocks[1..] {
            extent.enclose(block);
        }
        let cell_fraction = 1.0_f64.min(4.0 / (blocks.len() as f64).sqrt());
        let max_width = (extent.max_x - extent.min_x) * cell_fraction;
        let max_height = (extent.max_y - extent.min_y) * cell_fraction;

        let samples = 32.min(blocks.len());
        let mut scattered = 0;
        for sample in 0..samples {
            let block = blocks[sample * blocks.len() / samples];
            if block.max_x - block.min_x > max_width || block.max_y - block.min_y > max_height {
                scattered += 1;
            }
        }

        let (order, nodes) = if scattered * 2 >= samples {
            segment_tree(&segments)
        } else {
            block_tree(&segments, &blocks, max_width, max_height)
        };

        // Preserve the Swift candidate's leaf order and original segment IDs.
        let segments = order.into_iter().map(|i| segments[i]).collect();
        Self { segments, nodes }
    }

    #[allow(clippy::too_many_arguments)]
    fn search(
        &self,
        node_index: u32,
        lower_bound: f64,
        x: f64,
        query_y: f64,
        preferred: f64,
        range: Option<(f64, f64)>,
        best: &mut Best,
    ) {
        if lower_bound > best.radius_squared {
            return;
        }

        let node = self.nodes[node_index as usize];
        // A nearby road may be entirely behind the remaining route. Prune
        // only disjoint windows so both segments at a shared vertex compete.
        if range.is_some_and(|(lower, upper)| node.max_metres < lower || node.min_metres > upper) {
            return;
        }
        if node.left == NO_CHILD {
            for &segment in &self.segments[node.span()] {
                let end_metres = segment.start_metres + segment.length;
                if let Some((lower, upper)) = range {
                    if end_metres < lower || segment.start_metres > upper {
                        continue;
                    }
                }

                let qx = x - segment.x;
                let qy = query_y - segment.y;
                let denominator = segment.dx * segment.dx + segment.dy * segment.dy;
                let mut fraction = if denominator > 0.0 {
                    ((qx * segment.dx + qy * segment.dy) / denominator).clamp(0.0, 1.0)
                } else {
                    0.0
                };

                if let Some((lower, upper)) = range {
                    let lower = (lower - segment.start_metres) / segment.length;
                    let upper = (upper - segment.start_metres) / segment.length;
                    fraction = lower.max(upper.min(fraction));
                }

                let dx = qx - segment.dx * fraction;
                let dy = qy - segment.dy * fraction;
                let squared = dx * dx + dy * dy;
                if squared > best.radius_squared {
                    continue;
                }

                let metres = segment.start_metres + segment.length * fraction;
                let distance = squared.sqrt();
                if distance >= best.distance - TIE {
                    let preference = (metres - preferred).abs();
                    let best_preference = (best.metres - preferred).abs();
                    let earlier = metres < best.metres
                        || (metres == best.metres && segment.index < best.index);
                    if (distance - best.distance).abs() > TIE
                        || !(preference < best_preference
                            || (preference == best_preference && earlier))
                    {
                        continue;
                    }
                }

                best.distance = distance;
                best.metres = metres;
                best.index = segment.index;
                best.radius_squared = (distance + TIE) * (distance + TIE);
            }
        } else {
            let left = self.nodes[node.left as usize].distance_squared(x, query_y);
            let right = self.nodes[node.right as usize].distance_squared(x, query_y);
            if left <= right {
                self.search(node.left, left, x, query_y, preferred, range, best);
                self.search(node.right, right, x, query_y, preferred, range, best);
            } else {
                self.search(node.right, right, x, query_y, preferred, range, best);
                self.search(node.left, left, x, query_y, preferred, range, best);
            }
        }
    }

    fn nearest(
        &self,
        latitude: f64,
        longitude: f64,
        preferred: f64,
        range: Option<(f64, f64)>,
    ) -> Option<EPNearestResult> {
        let query_y = mercator_y(latitude);
        let mut best = Best {
            distance: f64::INFINITY,
            metres: 0.0,
            index: 1,
            radius_squared: f64::INFINITY,
        };

        let x = longitude * PI / 180.0;
        for shift in [0.0, -2.0 * PI, 2.0 * PI] {
            let shifted_x = x + shift;
            self.search(
                0,
                self.nodes[0].distance_squared(shifted_x, query_y),
                shifted_x,
                query_y,
                preferred,
                range,
                &mut best,
            );
        }

        best.distance.is_finite().then_some(EPNearestResult {
            metres: best.metres,
            segment_index: best.index,
        })
    }
}

fn aligned_nonnull<T>(pointer: *const T) -> bool {
    !pointer.is_null() && pointer.is_aligned()
}

fn ffi_status(action: impl FnOnce() -> i32) -> i32 {
    // Exports only publish a fully constructed handle/result. No mutable
    // index state or borrowed Swift state can be left partially changed.
    match catch_unwind(AssertUnwindSafe(action)) {
        Ok(status) => status,
        Err(payload) => {
            // A user-supplied panic payload could itself panic during Drop.
            // Do not let that second panic escape the C boundary.
            forget(payload);
            EP_ROUTE_PANIC
        }
    }
}

/// # Safety
/// Non-null pointers must refer to live, aligned allocations of the declared
/// extent. Output storage must not alias input storage.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ep_index_create(
    vertices: *const EPRouteVertex,
    count: usize,
    out_index: *mut *mut EPRouteIndex,
) -> i32 {
    if !aligned_nonnull(out_index) {
        return EP_ROUTE_INVALID_ARGUMENT;
    }
    // SAFETY: Alignment/null are checked; the caller guarantees writable,
    // live output storage that does not alias the input.
    unsafe { out_index.write(ptr::null_mut()) };

    if !(2..=MAX_VERTICES).contains(&count) || !aligned_nonnull(vertices) {
        return EP_ROUTE_INVALID_ARGUMENT;
    }

    ffi_status(|| {
        // SAFETY: The caller guarantees count initialized vertices in one
        // live allocation. The bounded count fits isize::MAX bytes; pointer
        // alignment/null are checked. This borrow never leaves the call.
        let vertices = unsafe { slice::from_raw_parts(vertices, count) };
        if !vertices_valid(vertices) {
            return EP_ROUTE_INVALID_ARGUMENT;
        }
        let index = Box::new(EPRouteIndex::from_vertices(vertices));
        // SAFETY: Output validity is the same checked caller contract above.
        // Ownership transfers only after successful complete construction.
        unsafe { out_index.write(Box::into_raw(index)) };
        EP_ROUTE_OK
    })
}

/// # Safety
/// index must be a live handle returned by ep_index_create. out_result must
/// be valid, aligned, writable and disjoint from the index. The handle must
/// remain alive throughout the call.
#[allow(clippy::too_many_arguments)]
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ep_index_nearest(
    index: *const EPRouteIndex,
    latitude: f64,
    longitude: f64,
    preferred_metres: f64,
    has_range: i32,
    lower_metres: f64,
    upper_metres: f64,
    out_result: *mut EPNearestResult,
) -> i32 {
    if !aligned_nonnull(out_result) {
        return EP_ROUTE_INVALID_ARGUMENT;
    }
    // SAFETY: The caller guarantees live writable output storage disjoint
    // from the index; alignment and null were checked above.
    unsafe { out_result.write(EPNearestResult::default()) };

    if !aligned_nonnull(index)
        || !latitude.is_finite()
        || !(-90.0..=90.0).contains(&latitude)
        || !longitude.is_finite()
        || !(-180.0..=180.0).contains(&longitude)
        || !preferred_metres.is_finite()
        || (has_range != 0 && has_range != 1)
    {
        return EP_ROUTE_INVALID_ARGUMENT;
    }

    let range = if has_range == 1 {
        if !lower_metres.is_finite() || !upper_metres.is_finite() || lower_metres > upper_metres {
            return EP_ROUTE_INVALID_ARGUMENT;
        }
        Some((lower_metres, upper_metres))
    } else {
        None
    };

    ffi_status(|| {
        // SAFETY: The caller guarantees this live immutable handle remains
        // owned during the call and is not concurrently destroyed.
        let index = unsafe { &*index };
        match index.nearest(latitude, longitude, preferred_metres, range) {
            Some(result) => {
                // SAFETY: The same output validity/disjointness contract
                // applies; the complete value is published in one write.
                unsafe { out_result.write(result) };
                EP_ROUTE_OK
            }
            None => EP_ROUTE_NO_MATCH,
        }
    })
}

/// # Safety
/// A non-null argument must be a live handle returned by ep_index_create,
/// not previously destroyed, with no concurrent or pending users.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ep_index_destroy(index: *mut EPRouteIndex) -> i32 {
    if index.is_null() {
        return EP_ROUTE_OK;
    }
    if !aligned_nonnull(index) {
        return EP_ROUTE_INVALID_ARGUMENT;
    }
    ffi_status(|| {
        // SAFETY: The caller returns exclusive ownership of the original
        // Box allocation exactly once, with no outstanding borrowed users.
        unsafe { drop(Box::from_raw(index)) };
        EP_ROUTE_OK
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vertex(longitude: f64, y: f64, metres: f64) -> EPRouteVertex {
        EPRouteVertex {
            longitude_degrees: longitude,
            mercator_y: y,
            cumulative_metres: metres,
        }
    }

    fn make_index(vertices: &[EPRouteVertex]) -> EPRouteIndex {
        assert!(vertices_valid(vertices));
        EPRouteIndex::from_vertices(vertices)
    }

    fn assert_near(actual: f64, expected: f64) {
        assert!(
            (actual - expected).abs() < 0.00001,
            "{actual} differs from {expected}"
        );
    }

    #[test]
    fn ties_keep_preferred_pass_then_earlier_segment() {
        let d = 0.002;
        let y = d * PI / 180.0;
        let xy = [
            (0.0, 0.0),
            (d, 0.0),
            (0.0, y),
            (-d, 0.0),
            (0.0, 0.0),
            (0.0, -y),
            (-d, 0.0),
            (0.0, y),
            (d, 0.0),
            (0.0, 0.0),
        ];
        let vertices: Vec<_> = xy
            .iter()
            .enumerate()
            .map(|(i, &(x, y))| vertex(x, y, i as f64 * 100.0))
            .collect();
        let index = make_index(&vertices);

        let equal = index.nearest(0.0, 0.0, 200.0, None).unwrap();
        assert_near(equal.metres, 0.0);
        assert_eq!(equal.segment_index, 1);

        let later = index.nearest(0.0, 0.0, 400.0, None).unwrap();
        assert_near(later.metres, 400.0);
        assert_eq!(later.segment_index, 4);

        let boundary = index.nearest(0.0, 0.0, 0.0, Some((400.0, 400.0))).unwrap();
        assert_near(boundary.metres, 400.0);
        assert_eq!(boundary.segment_index, 4);
    }

    #[test]
    fn range_clips_projection_and_can_exclude_route() {
        let index = make_index(&[
            vertex(0.0, 0.0, 0.0),
            vertex(0.01, 0.0, 100.0),
            vertex(0.02, 0.0, 200.0),
        ]);
        let clipped = index.nearest(0.0, 0.015, 0.0, Some((20.0, 40.0))).unwrap();
        assert_near(clipped.metres, 40.0);
        assert_eq!(clipped.segment_index, 1);
        assert!(
            index
                .nearest(0.0, 0.015, 0.0, Some((210.0, 220.0)))
                .is_none()
        );
    }

    fn next_fraction(seed: &mut u64) -> f64 {
        *seed = seed.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1);
        (*seed >> 32) as f64 / u32::MAX as f64
    }

    fn point_inside(vertices: &[EPRouteVertex], end: usize, fraction: f64) -> (f64, f64, f64) {
        let a = vertices[end - 1];
        let b = vertices[end];
        let y = a.mercator_y + (b.mercator_y - a.mercator_y) * fraction;
        let latitude = y.sinh().atan() * 180.0 / PI;
        let longitude = longitude_delta(
            a.longitude_degrees
                + longitude_delta(b.longitude_degrees - a.longitude_degrees) * fraction,
        );
        let metres = a.cumulative_metres + (b.cumulative_metres - a.cumulative_metres) * fraction;
        (latitude, longitude, metres)
    }

    #[test]
    fn window_pruning_preserves_segment_and_exact_distance() {
        let mut seed = 167;
        for scattered in [false, true] {
            let vertices: Vec<_> = (0..=2048)
                .map(|i| {
                    let lon = if scattered {
                        next_fraction(&mut seed) * 0.05
                    } else {
                        // Reverse direction at the halfway point to revisit each road.
                        (i as f64 - 1024.0).abs() * 0.0001
                    };
                    vertex(lon, 0.0, i as f64 * 3.7)
                })
                .collect();
            let index = make_index(&vertices);
            // Use the identical tree and leaf ordering, but let only the
            // original per-segment checks reject points outside the window.
            let mut reference = make_index(&vertices);
            for node in &mut reference.nodes {
                node.min_metres = f64::NEG_INFINITY;
                node.max_metres = f64::INFINITY;
            }
            for end in (1..vertices.len()).step_by(13) {
                let cursor = vertices[end].cumulative_metres;
                let lon = vertices[vertices.len() - 1 - end].longitude_degrees;
                for range in [
                    (cursor, cursor),
                    (cursor - 0.3, cursor + 0.2),
                    (cursor, vertices.last().unwrap().cumulative_metres),
                ] {
                    assert_eq!(
                        index.nearest(0.0, lon, cursor, Some(range)),
                        reference.nearest(0.0, lon, cursor, Some(range))
                    );
                }
            }
        }
    }

    #[test]
    fn scattered_layout_preserves_original_segment_ids_and_windows() {
        let mut seed = 107;
        let vertices: Vec<_> = (0..1_025)
            .map(|i| {
                let latitude = 37.0 + next_fraction(&mut seed) * 0.05;
                let longitude = -122.0 + next_fraction(&mut seed) * 0.08;
                vertex(longitude, mercator_y(latitude), i as f64 * 1_000.0)
            })
            .collect();
        let index = make_index(&vertices);
        for end in [1, 19, 137, 410, 811, 1_024] {
            let (lat, lon, expected) = point_inside(&vertices, end, 0.65);
            let result = index.nearest(lat, lon, 1_024_000.0, None).unwrap();
            assert_near(result.metres, expected);
            assert_eq!(result.segment_index, end);

            let start = vertices[end - 1].cumulative_metres;
            let clipped = index
                .nearest(lat, lon, 0.0, Some((start + 200.0, start + 400.0)))
                .unwrap();
            assert_near(clipped.metres, start + 400.0);
            assert_eq!(clipped.segment_index, end);
        }
    }

    #[test]
    fn repeated_date_line_crossings_find_both_world_copies() {
        let vertices: Vec<_> = (0..=256)
            .map(|i| {
                vertex(
                    if i % 2 == 0 { 179.99 } else { -179.99 },
                    mercator_y(50.0 + i as f64 * 0.001),
                    i as f64 * 1_000.0,
                )
            })
            .collect();
        let index = make_index(&vertices);
        for end in [1, 18, 73, 154, 256] {
            for fraction in [0.25, 0.75] {
                let (lat, lon, expected) = point_inside(&vertices, end, fraction);
                let result = index.nearest(lat, lon, 0.0, None).unwrap();
                assert_near(result.metres, expected);
                assert_eq!(result.segment_index, end);
            }
        }
    }

    #[test]
    fn clamped_polar_vertices_are_accepted() {
        let vertices = [
            vertex(170.0, mercator_y(89.9), 0.0),
            vertex(178.0, mercator_y(86.2), 100.0),
        ];
        assert!(vertices_valid(&vertices));
        let index = make_index(&vertices);
        let result = index.nearest(90.0, 174.0, 0.0, None).unwrap();
        assert_near(result.metres, 50.0);
        assert_eq!(result.segment_index, 1);
    }

    #[test]
    fn abi_checks_inputs_reports_no_match_and_frees_owned_index() {
        let vertices = [vertex(0.0, 0.0, 0.0), vertex(0.01, 0.0, 100.0)];
        let mut handle = ptr::null_mut();
        // SAFETY: The valid arrays and output variables remain live and
        // disjoint. Invalid null/count cases return before input borrowing.
        // The sole successful handle is queried synchronously then freed once.
        unsafe {
            assert_eq!(
                ep_index_create(ptr::null(), vertices.len(), &mut handle),
                EP_ROUTE_INVALID_ARGUMENT
            );
            assert!(handle.is_null());

            assert_eq!(
                ep_index_create(vertices.as_ptr(), MAX_VERTICES + 1, &mut handle),
                EP_ROUTE_INVALID_ARGUMENT
            );
            assert!(handle.is_null());

            let malformed = [vertex(0.0, 0.0, 0.0), vertex(0.01, 0.0, 0.0)];
            assert_eq!(
                ep_index_create(malformed.as_ptr(), malformed.len(), &mut handle),
                EP_ROUTE_INVALID_ARGUMENT
            );
            assert!(handle.is_null());

            assert_eq!(
                ep_index_create(vertices.as_ptr(), vertices.len(), &mut handle),
                EP_ROUTE_OK
            );
            assert!(!handle.is_null());

            let mut result = EPNearestResult::default();
            assert_eq!(
                ep_index_nearest(handle, 0.0, 0.005, 0.0, 0, 0.0, 0.0, &mut result),
                EP_ROUTE_OK
            );
            assert_near(result.metres, 50.0);
            assert_eq!(result.segment_index, 1);

            assert_eq!(
                ep_index_nearest(handle, f64::NAN, 0.005, 0.0, 0, 0.0, 0.0, &mut result),
                EP_ROUTE_INVALID_ARGUMENT
            );
            assert_eq!(result, EPNearestResult::default());

            assert_eq!(
                ep_index_nearest(handle, 0.0, 0.005, 0.0, 1, 110.0, 120.0, &mut result),
                EP_ROUTE_NO_MATCH
            );
            assert_eq!(result, EPNearestResult::default());

            assert_eq!(
                ep_index_nearest(handle, 0.0, 0.005, 0.0, 1, 80.0, 20.0, &mut result),
                EP_ROUTE_INVALID_ARGUMENT
            );
            assert_eq!(ep_index_destroy(handle), EP_ROUTE_OK);
            assert_eq!(ep_index_destroy(ptr::null_mut()), EP_ROUTE_OK);
        }
    }

    #[test]
    fn abi_panic_guard_returns_status() {
        assert_eq!(
            ffi_status(|| panic!("synthetic contained panic")),
            EP_ROUTE_PANIC
        );
    }
}
