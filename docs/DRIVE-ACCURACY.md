# Driving in Elsepin

## Google Maps and Apple Maps

Share one place or directions to **Elsepin → Save for review**. Open the app to check the link. You can also paste it under **Plan a route → Import from Maps**. Review places in order, choose matches for ambiguous names, confirm the mode and build the route. A trip can have up to eight intermediate stops. Imported stops start with no wait.

Full links are read on the phone. Reviewing a short link asks the original map provider to expand it. The importer checks redirects and never reads the clipboard automatically. Apple Maps builds the preview from your confirmed places. Its roads may differ from the path you shared. Avoidances and turn instructions do not transfer. Movement requires a separate Start action.

## Road limits

1. Keep a regional `.elspeeds` file in Files. In a **Drive** preview, go to **Summary → Road limits → Choose road map**.
2. Check the matched percentage, map date and listed intervals. No speed limit data means the target speed applies. The bar shows gaps in route order. Tap the target on the moving card to adjust speed. Each percentage measures matched distance on this route. A match indicates that geometry and direction fit a numeric map tag. It cannot confirm the current sign on the road.
3. Choose a speed up to **90 mph**. **Manual** overrides the map for all driving sections in this trip until you switch back to **Road limits**. The original targets and matched limits stay available. In Road limits mode, a lower limit caps the target. A 55 mph target stays at or below 55 on a 65 mph road. In a 25 mph section the car aims for 25 or slower. Turns, acceleration and stops may reduce speed further. Unmatched sections use the chosen target. No limit is inferred from a road class.
4. Enable **Smooth route movement** for gradual braking before lower limits, bends and planned stops. The existing default is off. With smoothing off, speed changes at the zone boundary. A speed change never imposes a stop.
5. Use **Turn off for this route** to clear the match. The last successfully matched map stays in the app cache until removed or evicted. Choose **Use saved road map** on a new drive. Reopening a library route or rebuilding a path requires a new match. A recovery checkpoint for an interrupted drive preserves its matched intervals on the original geometry.

The matcher runs once per request, off the main thread. It sends no route to a speed service and does no polling. The worker reads sorted intervals with binary search. Time estimates, stop-free rehearsal sections and turn previews use the same limits. Only Drive sections are capped. A map can be up to 256 MiB, and one match can span up to 1,000 km. A work limit bounds processing on especially dense maps. A file error preserves the current selection. A valid search with no matches clears the preview’s limits and keeps the saved map files. Earlier estimate-only layers are ignored in a mixed selection and cannot replace recorded maps.

The matcher samples about every 10 m. It requires compatible direction within 20 degrees, a segment within 7 m and a continuous match of at least 25 m. It drops conflicting nearby limits. It can miss short roads, ramps or offset map lines. Similar parallel roads and stacked roads can still produce a wrong match. Coverage is partial and depends on the map date and route. Use the data only for simulation.

See the [expanded California comparison](CALIFORNIA-REVIEW.md) for source disagreement and coverage limits.

## Motion and recovery

- Smooth Drive uses a 2.5 m/s² lateral acceleration target, up to 3 m/s² braking and 2.2 m/s² acceleration. The model accounts for distance traveled during the braking tick. It estimates bend radius at vertices and uses vertex spacing to avoid treating gentle freeway arcs as sharp corners.
- Turns of 60° or more get an exact point. With smoothing off, a shorter interval or two balanced intervals can absorb leftover distance. Normal commands are 500 ms apart with a 250 ms floor near corners. A stalled connection does not create a catch-up leap.
- Speed uses up to seven acknowledged points. It needs three samples spanning at least 0.75 s. Samples expire after 1.5 s without a fresh reply. Pausing, seeking and resuming reset the measurement.
- Fixed waits keep their duration. A retired light marker becomes a pass-through point. Its unused fallback duration is discarded. Pass-through points are marked complete after a confirmed write. Reopening a route preserves the same stop durations.
- Recovery avoids duplicate writes during a pause, repairs a missing checkpoint and preserves forced saves. The full map file is excluded from route history and backups.

## Compact state downloads

Build the recorded-only set from the symmetric base files and their regional JSON metadata with Python 3.11 and a C++17 compiler.

```sh
python3 scripts/road_regions/recorded_packs.py /path/to/base-packs /path/to/output
```

The exporter removes unknown records and any nearby speed that could be incorrectly applied after their removal. It retains original coordinates, verifies the input hashes and checks every exported record. The archive contains one file per state and its attribution. The offline reference data is separate from the IPA. These are simulation inputs, never a guarantee of posted speed or road coverage.

## Building a regional file

Use Python 3 with `osmium` 4.4.0 and a dated [Geofabrik](https://download.geofabrik.de/) OSM PBF extract containing a replication timestamp. Run this outside the iPhone app.

```sh
python3 -m pip install osmium==4.4.0
python3 scripts/build_road_limits.py region.osm.pbf region.elspeeds
```

The compiler reads [maxspeed](https://wiki.openstreetmap.org/wiki/Key:maxspeed) including explicit mph, metric values and forward/backward limits. It excludes conditional, lane-specific, variable and non-numeric rules. Nearby untagged roads help detect ambiguity. Road data is **© [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)**. The derived database is available under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Retain attribution and the license with any redistributed extract.

## California file

The 12 December 2026 [California extract](https://download.geofabrik.de/north-america/us/california.html) produced a 74,968,340-byte file. The compiler found at least one usable numeric direction on 308,590 of 1,251,217 selected OSM road ways. Ways have different lengths and roads often consist of several ways, so these counts cannot measure statewide mileage coverage.

The Swift matcher ran on six independent [Caltrans state highway alignment](https://caltrans-gis.dot.ca.gov/arcgis/rest/services/CHhighway/SHN_Odometer/FeatureServer/0) samples. Percentages round down. These bounded samples measure geographic agreement with the data. They do not establish legal accuracy, a typical match rate or an Apple Maps result.

| Sample | Distance matched | Sample length | Planner display |
| --- | ---: | ---: | ---: |
| I-80 east | 6.03 km | 11.47 km | 52% |
| I-80 west | 5.00 km | 10.31 km | 48% |
| I-880 north | 3.21 km | 13.29 km | 24% |
| I-880 south | 10.91 km | 13.80 km | 79% |
| SR-91 east | 9.05 km | 10.21 km | 88% |
| SR-91 west | 8.91 km | 10.19 km | 87% |

## Checks

The example chart uses the actual Swift motion code with an illustrative 2 km route, ideal half-second steps, a 90-degree turn at 900 m, three speed zones and a gap. At a 90 mph target, the corner speed was 9.41 mph. The modeled trip took 124 seconds with limits and 83.5 seconds with just the motion model. This exercise does not measure a physical iPhone or validate any posted sign.

The portable Linux suite passed 831 debug and 832 release tests. It omits Combine-dependent GPXImportReviewModel, Build92RegressionTests and ReviewHardeningTests. The 159 Python tests, app identity, appearance, helper packages, Swift parsing and project membership checks passed. Run the native Xcode suite and standard-size `drive-and-import` simulator focus on macOS. Verify device pairing, file selection, road-limit coverage, recovery, physical speed and energy separately.
