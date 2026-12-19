# How far can a nearby speed estimate take us?

**Keep the chosen speed in gaps.** A matching speed on either side of a missing stretch was a weak basis for overriding a user's target. In this test, just **0.69% of unmatched midpoints** had agreeing mapped speeds on the two outside sections. Of those 3,350 estimates, 315 differed from the federal record by more than 5 mph. Direct measurements of trip duration would be needed before promising a better ETA.

## What we tested

We ran the portable Swift road matcher over **1,076,803 disjoint groups of three adjoining sections** in all 50 states. We compared the app's 10 August 2026 recorded maps with the [FHWA Highway Performance Monitoring System 2024](https://catalog.data.gov/dataset/highway-performance-monitoring-system-hpms-2024) speed for the middle section. The matcher received coordinates alone. We rounded its numeric speeds to the nearest mph. The federal records supplied a comparison value for each section. They cannot establish a current posted sign, actual traffic speed or trip time.

| Check | Cases | Mean absolute difference | Within 1 mph | Over 5 mph |
| --- | ---: | ---: | ---: | ---: |
| Existing map match at the middle point | 590,419 | 1.46 mph | 84.48% | 48,887 |
| Equal map speeds 15 m beyond both ends of a section with an unmatched midpoint | 3,350 | 1.63 mph | 82.21% | 315 |
| Equal limits immediately bordering a 25–250 m gap containing the midpoint and wholly inside the section | 2,276 | 1.76 mph | 81.24% | 226 |

The latter two groups can overlap. Of 486,384 unmatched midpoints, 3,350 met the second rule. Only nine states had at least 100 such cases. California had 24, including six differences over 5 mph. Those counts are too small to predict local performance. [All state results](road-gap-results.csv) include the denominators.

Using federal data alone made the same idea look exceptionally good. When both neighboring federal records agreed, **99.96%** of 1,046,963 hidden middle sections were within 1 mph of that speed. Adjacent records can share the same original reporting decision. This test illustrates why we also checked real gaps against a separate map source.

## Scope and next decision

The input contained 5,428,625 speed-bearing federal features. For each state we sorted by object ID and selected triples without reusing any feature. Each join had exactly two recorded endpoints and followed the same direction. The middle section was 25–250 m long. Both outside sections were 25 m to 5 km. Each section had a chord length of at least 98% of its path length and adjacent headings differed by at most 15°. This identifies plausible continuity. Names, route IDs, junctions within a section and roads omitted from the federal source were unavailable. Separate carriageways can overlap. Missing geometry, shifted centerlines, different dates and rounding all affect disagreements. Sampling favors straight, speed-bearing roads and states reporting many small sections. The measured shares describe these windows only.

For broader coverage, test additional direction-specific state or county inventories against withheld roads. Keep conflicts, variable limits and ambiguous crossings unresolved. Count added **matched miles** separately from ETA estimates. For ETA research, measure absolute minutes of error on held-out complete drives with elapsed times, split by corridor and date, before replacing any fallback.

## Expanding measured coverage

The [2025 FHWA full-join services](https://geo.dot.gov/server/rest/services/Hosted) are a candidate for the next map comparison. On 19 December 2026, counts across all 50 state services returned 5,656,475 rows with speeds from 5 through 85 mph. California had 212,127. Query [the California layer](https://geo.dot.gov/server/rest/services/Hosted/HPMS_FULL_CA_2025/FeatureServer/0) with `where=speed_limit BETWEEN 5 AND 85`, `returnCountOnly=true` and `f=json`, substituting each state code. These counts include already covered roads and reflect how the agency splits its records. No 2025 values from this check were inserted into the app.

Compare direction and alignment on each section. Measure newly matched distance and conflicting speeds on independent corridors before combining sources. Two local comparisons worth repeating are [Kentucky’s state inventory](https://www.arcgis.com/home/item.html?id=dfcc5b766a784fc1bce06ce207bcb969) and [Johns Creek centerlines](https://www.arcgis.com/home/item.html?id=fba81fd855da406fbcae13f159df7b54). Preserve provenance, dates, licensing, applicability and restrictions.

## Reproduce

Use the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) for the scripts and the 136 matcher.

1. Obtain the two-dimensional WGS84 feature pages for each state from the DOT ArcGIS service at `https://geo.dot.gov/server/rest/services/Hosted/HPMS_FULL_CA_2024/FeatureServer/0/query`, replacing CA with each postal code. The run used `speed_limit >= 5 AND speed_limit <= 85`, `outFields=objectid,speed_limit`, `orderByFields=objectid ASC`, `geometryPrecision=6`, `returnGeometry=true`, `f=json` and 2,000 records per page. Advance by object ID and store gzipped JSON under `hpms/CA/*.json.gz`. Compare the counts with the CSV because service revisions can change results.
2. Use the [recorded state files](https://github.com/N3moStudio/Elsepin/tree/97c3a370eade9a9db05f90f4bf356b1def053283) together in a directory. The original recorded-only ZIP also works. The script checks each state against the app’s bundled SHA-256 manifest. Road database © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) via [MotoSema](https://motosema.com/documents-and-data), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
3. Run from the repository root with Swift 6 and Python 3.11 or later.

```sh
mkdir -p .build
swiftc -O Shared/RouteGeometry.swift Shared/RoadSpeedLimits.swift \
  scripts/road_regions/RoadGapProbe.swift -o .build/RoadGapProbe
python3 scripts/road_regions/validate_gap_estimates.py /path/to/hpms \
  --probe .build/RoadGapProbe --maps /path/to/maps > .build/road-gap-results.csv
```

Use `--states CA NY` for a smaller check. Omit both `--probe` and `--maps` for the federal-only comparison. In the CSV, `prior` uses only the preceding federal limit, `agree` requires both neighbors to agree and `short` also restricts the middle section to at most 100 m and each neighbor to at least 50 m. The Swift checks above are `mapped`, `missing` and `interior`. The `outside` row includes agreed outside estimates whether or not the midpoint already matched. Acceptance percentages use all eligible triples as the denominator. Distance-weighted fields use full middle section lengths as weights. They do not measure the actual distance matched within those sections.
