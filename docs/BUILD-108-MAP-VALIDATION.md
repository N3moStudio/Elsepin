# Build 108 map validation

## Automated simulator evidence

`ElsepinPerformanceUITests` runs three independent methods with the suffixes `MapZoomEmpty`, `MapZoomPins` and `MapZoomRoute`. The `map-feedback` and full `validate-native.yml` paths run all three. Each method measures one workload and retains its own pair of trial attachments before XCTest terminates the app. The per-method limits and acceptance assertions remain the same. The validation host renders the production SwiftUI Map at 850 m and 18,000 m, pairing a first visit with a repeat in each synthetic scenario. It uses separate fixed city centers for empty map, 180 saved pins, and an active synthetic 80,000-point route, so compare first and repeat within each workload. The test checks the fixture and settled camera and verifies that a substantial portion of the pin fixture is visible. An existing simulator tile cache can still satisfy a first visit.

The test records up to eight samples over about six seconds, beginning after XCTest returns from the Wide tap. It samples the central map crop, excluding most toolbars and fixture UI. The score downsamples the crop to a 64×64 grayscale raster, counts adjacent pixel differences of at least 12 levels, and marks a quadrant textured once 20 edges qualify. A useful sample requires at least three textured quadrants and a camera reading in the target distance range. Featureless water or parks can score low, and labels or overlays can score high. Inspect the exported images before interpreting a result.

The timing JSON includes screenshot request/capture intervals from a monotonic clock, quantized in 50 ms units, and the time for XCTest to return from the Wide tap. Compare the first sample meeting the proxy and the span from first to last sample in the longest consecutive low-texture sequence at the target camera. An isolated low-texture sample has a zero sample span. Missing useful samples mean the bounded observation saw none. Screenshot transport and XCTest's quiescence wait limit sensitivity to short blanks and introduce automation latency. Camera settlement is a separate observation. The test uses no tile-readiness or performance threshold assertion.

Each trial's `appProcessUsage` begins inside the validation app just before requesting the wide camera and ends after the final screenshot and camera/workload checks. The two `getrusage(RUSAGE_SELF)` snapshots give cumulative user plus system CPU in microseconds, with the interval CPU delta and monotonic elapsed time reported separately. Darwin's `ru_maxrss` is the app process's lifetime peak resident size in bytes. An unchanged peak says the trial did not exceed an earlier high-water mark. It cannot show current or per-trial resident memory. The readings include concurrent work in the validation app, such as the active route, and exclude other processes. Use Instruments to attribute work to MapKit or app code, inspect the current footprint, or collect signed-phone results. [Darwin getrusage manual](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/man/man2/getrusage.2).

The iOS 26.2 functional build gate requires all three named map-zoom methods to pass. It reports individual outcomes separately from launch and tab timing. A timed-out workload cannot stand in for an unreported workload. The artifact exporter can also recover allowlisted evidence from earlier combined-method runs. Its `ios26-map-visual-evidence` artifact contains the allowlisted map crops and timing JSON, the expanded and collapsed route tray, Solid and Glass map and preview captures, and the large-text direction step, when those captures are reached. The other native workflow uses `simulator-map-zoom-evidence` for benchmark crops and timing only.

The functional export also accepts the held tray before relaunch, the pin-width
slider if reached in Appearance, the planner after restoring the previous path
and the contextual leg editor on both sides of the switch. Its close and wide
route images come from the same active-route pinch fixture. The wide image is
captured once the pins hide above the cutoff and the scale changes. The close
image is captured when the initial pins are visible. These screenshots document
visible states in a synthetic fixture. The case can fail at a later assertion,
and an unreached layout has no exported image. Retention is seven days. The
build gate does not upload its raw XCTest bundle or full attachment directory.

## First and repeat zoom

Record the build and source, device/OS, style, map region, starting camera, target camera, network, and pin/route counts. Capture a fixed-frame-rate recording with the gesture visible or a synchronized tap marker. Use a fresh region for the first pass, with the same starting and target camera for its repeat. Do three paired runs where practical. Cover no pins/route, a large pin set, and a large active route. Retain the user's Library. Use disposable validation data or choose an unvisited region.

Before reviewing the recording, choose a consistent threshold for useful map content, such as identifiable road detail across the prescribed central half of the target viewport. In the recording, mark the frame where the zoom begins and the first frame meeting that threshold. Count all frames between those marks for which the prescribed target area is blank. Keep the original annotations and recording alongside any reported medians. Use actual presentation timestamps for variable-rate recordings.

For a fixed-rate recording, enter one CSV row per observation. Use the same `case` for a pair and phase `first` or `repeat`. Required header:

```csv
case,phase,gesture_frame,useful_frame,blank_frames
```

```sh
python scripts/map_visual_timing.py map-marks.csv --fps 60
```

During each run record whether pan, pinch, rotation, Fit route, selection and long press respond. Where available, capture matched CPU and memory traces. The existing `map_viewport_settled` event gives camera settlement timing. The primary map uses SwiftUI Map and visual evidence is required to infer whether visible tiles were ready. The drawing map's UIKit render callback applies to that separate renderer. Rust route indexing only affects Elsepin-owned computation. [Apple MapKit render completion](https://developer.apple.com/documentation/mapkit/mkmapviewdelegate/mapviewdidfinishrenderingmap(_:fullyrendered:)).

## Joystick and follow

On a disposable signed-phone session, record the screen and redacted movement/transport diagnostics with synchronized clocks. Exercise 85 and 200 mph, close and wide zoom, sharp direction changes and both portrait and landscape. Include a manual pan then explicitly resume Follow. Record confirmed position samples, engine ticks and native write acknowledgments separately from visual positions and camera adjustments. For each run record the longest apparent marker standstill, visible clipping behind controls, and time from entering a close-to-edge region until the camera responds. The existing 0.25 s joystick engine scheduler sets nominal tick cadence. Actual acknowledgment cadence depends on the device connection.

Compare CPU, memory and energy on matched phone runs at rest, moving, with the map hidden and when the joystick stops. Use the [energy review](ENERGY-REVIEW.md) for capture guidance. Simulator fixtures validate UI and geometry, while signed-device evidence is needed for real writes and power. None of these measurements have been collected for this candidate on Windows.

## Controls, surface and gestures

The session-and-map batch also captures the prepared route at Smallest and the joystick at Standard, each expanded and collapsed. The tests check that the decorated tray shrinks by over 20 pt, the collapsed primary action is within 17 pt of the tray top, and Saved, Joystick and the handle retain distinct 44 pt targets on the same row. The prepared route keeps Start and its adjacent dismiss action. The joystick keeps its movement controls and allows explicit Stop.

- Run the active tray collapse and movement editor gesture cases in `ElsepinFlowUITests` on the remote Mac. Record whether the runner reached the named assertions. Include Smallest, Standard and the largest accessibility setting, with light and dark appearances. Compare first/expanded and collapsed screenshots with the same camera.
- Change Surfaces to Solid then Liquid Glass. Inspect the real map toolbar, active and preview trays, map scale and place actions. Verify persistence after relaunch and check Reduce Transparency and Increase Contrast. Check the scale separately in Low Power Mode, and compare native tab/navigation surfaces on the applicable OS.
- Drag the speed slider from its center toward the trailing side, then repeat starting just above or below the track. Verify native leading-edge Back and Back button, vertical scrolling, sheet handle dismissal and route-card paging individually. A full-content Back recognizer is documented on iOS 26. Observe the actual entry point on device to confirm that this was the recognizer behind the user's report. [Apple's content-area Back gesture](https://developer.apple.com/documentation/uikit/uinavigationcontroller/interactivecontentpopgesturerecognizer).

See [the requirements checklist](BUILD-108-CHECKLIST.md) for the remaining pin cutoff and scale matrix.
