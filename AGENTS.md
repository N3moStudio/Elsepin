# Elsepin project guide

## Start each Elsepin chat

1. Read [current work](docs/CURRENT-WORK.md) and the opening decisions in [Elsepin style and decisions](docs/ELSEPIN-STYLE.md). Check the branch and build in `project.yml`. The guide labels the build it describes. A review build can be ahead of `main`.
2. Before changing a screen, read its section in the guide and inspect the existing native components. For Settings, compare the [chosen directory](docs/design/Settings-order-A.png) and [Session safety](docs/design/Session-safety-A.png). Keep user preferences, approved decisions and pending feedback distinct. Carry out the current request only.
3. When a decision, default, issue status or implementation changes, update the relevant guide section and the short current-work summary in the same workstream. Include the build or branch, the screen path, what was verified and what remains open. Record a confirmed decision once, replace superseded advice and keep the test evidence in the change ledger. Keep personal captures, credentials and raw conversations out of Git.
4. Keep the public handoff in sync when publishing authorized documentation changes. Check that the default branch can reach the latest decisions even when the implementation is on a review branch. Keep branch-specific build records intact. A documentation update never authorizes an app release, website deployment or merging unreleased code.

## Project conventions

- Version/build policy: every newly packaged code revision gets a new monotonically increasing `CURRENT_PROJECT_VERSION`, even before physical-phone acceptance. An exact-source retry may keep its candidate number. Keep app and extension values aligned in `project.yml`, and record source/run evidence. Official release notes must carry matching `Build N` and `<!-- elsepin-build: N -->` metadata from the verified IPA. Do not publish merely to update this metadata.
- Cost preference: use a smaller available model for bounded metadata, documentation and test-support tasks when delegation saves work. Preserve technical meaning when humanizing copy. The lead remains responsible for integration and evidence; do not switch provider billing or expose credentials to save tokens.

- The app and releases share `N3moStudio/Elsepin` (repository ID 1435164582) on `main`. Preserve prior author credits. Use [project history](docs/history/README.md) for earlier records and this repository’s Actions runs for new evidence. See [current work](docs/CURRENT-WORK.md).
- Read [current work](docs/CURRENT-WORK.md) when starting a workstream and [chat workflow](docs/CHAT-WORKFLOW.md) for handoffs or optional external supporting analysis.
- App sources remain under `Elsepin/`, extension under `ElsepinActivity/`, portable rules/tests under `Shared/` and `Tests/`. The visible product is Elsepin; do not blindly rename compatibility identifiers. Helpers are in `Companion/` and `CloudFindMy/`; the deployed website lives in `website/` under separate license terms.
- Before building, read [building](docs/BUILDING.md). Preserve the existing release tags, downloads and separately deployed website. Use the packaging workflow authorized for the candidate. GitLab remains private. Codemagic free minutes are exhausted; do not enable paid billing or retry unchanged quota blocks. Local native builds require macOS/Xcode and XcodeGen; discover tools before assuming availability. `project.yml` is authoritative; regenerate `Elsepin.xcodeproj` before native builds.
- Use standard iPhone text size for routine simulator checks and screenshot galleries. Run enlarged Dynamic Type scenarios only when explicitly requested, using the single-test selection or the dedicated text focus. Keep other accessibility coverage, including contrast and Reduce Motion.
- Checks include `swift test`, `python3 -m unittest discover -s scripts/tests -v`, identity/appearance checks and helper tests documented in BUILDING.md. Portable tests do not prove device pairing, signing, accessibility, gestures, battery or provider accounts.
- Before identity changes read [brand map](docs/BRAND-MAP.md); before backup changes read [backups](docs/BACKUPS.md). Preserve defaults/Keychain keys, bundle IDs, app group and existing backup formats unless implementing an explicit migration. Retain required third-party notices and keep credentials out of source.
- Elsepin remains the full product: never copy Veypax paid gates into it. Widgets prepare a pin and always require manual in-app confirmation before movement. Keep Stop available.
- Locate related code with [app map](docs/APP-MAP.md); maintain historical evidence in [change ledger](docs/CHANGE-LEDGER.md). User approval is still required by task scope for publication; a handoff does not grant it.
- Before visual polish, read [UI polish constraints and evidence](docs/UI-POLISH.md). Supplemental web design skills must preserve Elsepin's approved native appearance and interactions.
- Group related editor controls with spacing/dividers; do not give every small control its own rounded card. Preserve native Back/edge-swipe in pushed editors. Use the current design guide for the planner structure. UI-POLISH records earlier iterations.
- Test packages require a separate private delivery. Keep signed credentials, pairing files and build artifacts outside source control.
- For battery work, consult [energy review](docs/ENERGY-REVIEW.md); source review is not measured battery evidence.

- Before changing library/preference persistence, read [Dev Mode isolation](docs/DEV-MODE.md). Keep demo writes isolated, capture destinations before async work, and preserve real session-clear evidence and credentials.
