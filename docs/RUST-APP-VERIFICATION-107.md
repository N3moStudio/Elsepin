# Rust app verification — candidate 107

Verified 3 December 2026 at source `b26d359959ce7f2adda74527772d6568a53241ad`.
[Native run 47190522031](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47190522031)
completed successfully. The app and Live Activity extension remain 2.6.1 (107);
this source was packaged successfully in run 47231181809 and verified locally.

## Results

| Verification | Result |
| --- | --- |
| Production app + Live Activity extension, Xcode 27.2 | Passed; all 3 live Rust exports present |
| Portable Swift checks | 747 passed |
| Python regression checks | 127 passed |
| Rust unit tests | 7 passed; formatting and Clippy passed |
| Production adapter on ARM host and iOS 26.2 Simulator | Passed on both |
| UI tests | 16 distinct methods passed; 0 failed, 0 skipped |
| Encryption / receipt / deletion controls | 18 passed in run 47195832009 at controls 83fb103b |

Each adapter execution checked 7,115 nearest results against the original Swift index
and the exhaustive fallback, 2,860 candidate lists, 256 concurrent reads and 16
release/recreate cycles, plus C status/malformed input/oversized-route fallback cases.
The moving UI case confirms the actual active route shares and queries its Rust index.
The validation app stubs device connectivity; the production build includes the real engine.

The UI run covered startup; large-text Map options and saved style; idle and moving
marker picker round trips; route swipe and Pause/Resume/Stop; deferred loading;
native navigation; unreadable-trip export protection; first-launch pin search;
provider-response reuse; marker hint dismissal; stale search cancellation; address
refresh; tab and launch performance; selective backup export/import through Files
and persistence after relaunch. No case was dropped or given a longer acceptance
limit to obtain this result. Setup required one bounded simulator recovery.

## Paired production-adapter measurements

The same optimized harness alternated Swift and Rust in 13 pairs per fixture,
discarding the first two warm-up pairs, with 128 queries per measured construction.
These figures use the iOS Simulator run, not a physical iPhone.

| Route fixture | Swift construction median | Rust construction median | Time reduction | Swift / Rust query p95 |
| --- | ---: | ---: | ---: | ---: |
| 2,000-point rolling route | 0.301 ms | 0.099 ms | 67.0% | 1.500 / 0.459 microseconds |
| 80,000-point rolling route | 23.221 ms | 13.299 ms | 42.7% | 6.042 / 5.584 microseconds |
| 80,000-point hairpins | 40.806 ms | 10.904 ms | 73.3% | 7.584 / 7.458 microseconds |

ARM host construction medians were 0.193 / 0.047 ms, 15.496 / 9.683 ms and
20.524 / 5.029 ms respectively (Swift / Rust). Query tails improve much less on the
largest simulator cases than construction does. Existing caching amortizes index
construction; these percentages must not be presented as whole-app speed gains.

No battery-life, heat, physical-device memory or long-session reliability gain has
been measured. The previous standalone benchmark had a larger Rust binary/RSS and
a small off-route query regression. Passing these checks supports the tested behavior,
not a guarantee for all routes, devices, Files providers, pairing or real sessions.

## Delivery state

Package run 47231181809 passed from exact source b26d3599. The resulting IPA is
20,331,691 bytes, SHA-256 66f56f9c6b3f72e9b69e6549d7ca7cc06eab9b0e7a0d598bffaefa92c01d6560.
Authenticated local decryption, digest/size, both bundle identities/builds and embedded
helper verification passed. Cleanup run 47232341199 deleted ciphertext artifact
15786542303 and confirmed absence. The verified local IPA is ready for device signing;
private chat upload failed without a successful save receipt. No public release exists.

The optional Intel comparison 47191427020 at 88523db4 used identical app/test code.
Production, portable, Rust host/simulator and simulator compilation checks passed.
XCTest then exited 65 during startup, reported as runner_or_process_failure without a
named test result; later UI batches were skipped. The exact cause is unresolved.
The Intel machine had 4.54 GB free before boot, then 16.9 MB free and a one-minute
load of 496.32 on 4 CPUs after boot. Twice the RAM did not prevent severe setup load.
This diagnostic failure does not change the verified ARM source selected for packaging.
