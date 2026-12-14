# California speed data review

13 December 2026 · Recorded-only maps, builds 125–128

**Keep the manual target available wherever speeds are missing or disputed.** The
California comparison measures agreement between inventories. We have no
independent observation of the current sign for each direction. A 99% accuracy
claim would be unsupported.

## What we measured

The portable Swift matcher reproduced the original 1,000 California paths.
Expanding the same length filter to every eligible California path in the 2024
federal Highway Performance Monitoring System (HPMS) reduced agreement further.
The larger set contains the original sample. The nationwide figure of 82.84%
was weighted over matched distance in the original 49,189-path sample.

| Reference and road map | Paths | Path km | Mapped km | Coverage | Within 1 mph | Mean absolute difference |
|---|---:|---:|---:|---:|---:|---:|
| Original HPMS sample, compact | 1,000 | 305.5 | 128.6 | 42.11% | 43.59% | 6.21 mph |
| All eligible HPMS, compact | 21,068 | 5,837.3 | 2,598.1 | 44.51% | 39.45% | 6.40 mph |
| All eligible HPMS, compact with 3 m radius | 21,068 | 5,837.3 | 2,153.0 | 36.88% | 39.13% | 6.49 mph |
| All eligible HPMS, August base file | 21,068 | 5,837.3 | 2,806.1 | 48.07% | 40.13% | 6.22 mph |
| All eligible HPMS, December OSM extract | 21,068 | 5,837.3 | 2,815.3 | 48.23% | 40.55% | 6.16 mph |
| LA County first sample, compact | 690 | 324.5 | 76.3 | 23.53% | 87.28% | 1.04 mph |
| LA County second sample, compact | 1,136 | 414.7 | 123.8 | 29.86% | 86.69% | 0.75 mph |

Coverage is matched distance divided by sampled distance. Both agreement and
mean absolute difference use only matched distance, rounding each recorded
limit to whole mph. Geography, road mix, alignment, direction and dates vary.
Repeated or adjacent sections can represent the same corridor. The LA samples
contain no reference speed over 55 mph and cover only one county.

## Where disagreement concentrates

- Of 1,573.2 km of disagreement on the larger HPMS set, 920.5 km differed by
  at least 10 mph. The largest pair was 65 mph in HPMS and 55 mph on the map
  (311.0 km). Another 136.0 km showed 70 versus 65, and 122.8 km showed the
  opposite. A uniform offset or unit conversion cannot resolve these pairs.
- The map matched 80.54% of interstate distance (HPMS class 1), with 59.67%
  agreement. For minor arterials (class 4), it matched 40.50%, with 25.47%
  agreement. For HPMS route `SHS_001._P`, all 1,683 eligible paths carried a
  federal speed of 60, 65 or 70 mph. Only 4.67% of the 181.6 mapped km agreed.
- We restricted both HPMS and a [Caltrans District 5 layer](https://www.arcgis.com/home/item.html?id=cd653c67b8d34d3880f3ea786b0b45f1)
  to route 1. The district layer matched 131.7 km of those paths and agreed with
  HPMS on 3.46% of the matched length. The district and compact map speeds
  were identical over 11.99% of the 116.1 km both matched. The district item was
  last updated in 2022. This three-way disagreement warrants current sign
  checks before making substitutions.
- Removing missing and ambiguous records reduced coverage by 3.56 percentage
  points. Every compact match on these paths kept its original whole-mph value.
  The newer December file and the compact file also agreed on 99.81% of their
  2,532.2 km of overlap. Both derive from OpenStreetMap, so this comparison
  checks exports rather than independently validating posted speeds.

## Recommendation

Keep the 7 m matcher. Reducing its radius to 3 m lost 445.1 km of matches and
slightly lowered agreement. Avoid assigning neighboring speeds or replacing
all California values with either government layer. Prioritize dated, directional
checks on route 1 and on class 4 corridors with 65/55 disagreements. Track both
coverage and error on separate corridors before adopting new data. No input
files, installation packages or production matching thresholds changed in this review.

## Reproduce

Use Python 3.11+ and Swift 6 from the repository root. Run the first two
arguments for the baseline. All other switches are optional. The script
compiles the portable matcher from the app sources. The radius experiment
compiles a separate copy in a temporary directory. The District 5 check uses
a temporary local layer and exports no agency geometry.

```sh
python3 scripts/road_regions/compare_california.py HPMS/CA compact/us-california.elspeeds \
  --strict-radius --classes HPMS/classes --district5 district5 \
  --alternate base/us-california.elspeeds \
  --alternate California-2026-12-12.elspeeds \
  --county first/CA.json --county second/CA.json
```

- The [FHWA California feature service](https://geo.dot.gov/server/rest/services/Hosted/HPMS_FULL_CA_2024/FeatureServer/0)
  supplied 48,165 records. Save ordered ArcGIS JSON pages as zero-padded
  `*.json.gz` in each directory. Query `objectid > last AND speed_limit >= 5 AND speed_limit <= 85`
  starting at zero, ascending object ID, 2,000 rows per page, WGS84 geometry at
  six decimal places and fields `objectid,speed_limit`. For the class join use
  the same pages with fields `objectid,speed_limit,f_system,route_id,routenumber,county_id`
  and omit geometry. The script checks every ID and speed before grouping.
  Eligible paths span 150–5,000 m. Seed `912:CA` samples 14 of the 25 pages,
  up to 600 features per selected page, then 1,000 eligible paths.
- For [District 5](https://services1.arcgis.com/8CpMUd3fdw6aXef7/arcgis/rest/services/Story_Map_Geometry_Repaired_Layers_Speed_Limit/FeatureServer/0)
  use the same page size, WGS84 precision and ascending `fid > last` with
  `fid,route,speed_limit`. The snapshot included 28,921 features.
- The [LA County Speed Network](https://services.arcgis.com/RmCCgQtiZLDCtblq/arcgis/rest/services/VZ_Left_Turn_Collision_Street_Elements/FeatureServer/2)
  samples use the first 1,000 and last 1,500 records ordered by OBJECTID with
  non-null Speed, filtered to valid 5–85 mph paths of 50–10,000 m. The second
  sample additionally requires multiples of five and excludes repeated endpoint
  pairs rounded to four decimals, in either order. County inputs are arrays of
  `{"mph": 35, "path": [[longitude, latitude], ...]}`.
- See [the export guide](DRIVE-ACCURACY.md) for road map inputs. The August
  compact SHA-256 is `a47e0edc857e07872314b7ba96d9963b75d037e6fae3fe1a5170e1310f146e70`.
  The HPMS ordered feature digest is `6051526b16f8d6aff3752148333fcfd49f04e2705532f7618811980734020784`.
  Service updates can change results. Road data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)
  via [MotoSema](https://motosema.com/documents-and-data), ODbL 1.0.
