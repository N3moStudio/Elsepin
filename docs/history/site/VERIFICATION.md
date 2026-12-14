# Local website verification · 10 December 2026

[Project history](../README.md) · Original website notes · [Website terms](../../../NEW-ADDITIONS-LICENSE.md)

## Guided product screens and landing page

The homepage uses a prepared route, planner, active trip, and saved Library from the verified guided iPhone run. The developer inventory records the named files and digests. [Capture sources](SCREENSHOTS.md)

The public download action resolves to Elsepin’s existing public 2.6.1 release. [Public release](https://github.com/N3moStudio/Elsepin-Releases/releases/tag/v2.6.1)

The plan cards show Vanish Mobile, Ghost Me, and Elsepin in that order. The US annual rates shown are $74.99 for Vanish Mobile, $69.95 for Ghost Me, and $0 for Elsepin. Vanish Mobile lists a one-time Mac or PC installation and subsequent phone use. Ghost Me requires the desktop app to change the iPhone or iPad’s location and lists $14.95 as its monthly option. Elsepin controls run on the phone after sideloading and pairing. Third-party signing costs vary. The plan lists stick to documented features. Pricing checked December 10, 2026. [Vanish Mobile pricing](https://getvanish.app/mobile) · [Vanish setup](https://getvanish.app/iphone-location-spoofer-without-computer) · [Vanish features](https://getvanish.app/vanish-vs-imyfone) · [Ghost Me pricing and requirements](https://www.getghostme.com/pricing) · [Elsepin setup](https://elsepin.onrender.com/guide.html)

The compact studio, four gallery cards, and supporting pages passed 11 export tests and 63 browser checks in Chromium and WebKit. The 23 automated accessibility scans reported zero violations. Checks covered 320px layouts, 200% text, photo dismissal, cross-page icon selection, blocked storage, and keyboard navigation. All 37 files served by Render matched the verified export. The live browser check also covered keeping two tabs in sync and clearing the preference with Reset. [Published revision](https://github.com/N3moStudio/Elsepin-Releases/commit/9b1621719e3648851801d4cac7b799882c2c88a7)

The whole hero was reviewed at 390 and 1440 CSS pixels. The refraction control opens the prepared-route screenshot. The download text on Bloom pink has an 8.5:1 contrast ratio. Supporting copy on black has a 10.0:1 ratio. The headline, phones, and download button stayed distinct when the render was blurred.

The previous website revision with selectable materials passed 10 export tests, 51 Chromium and WebKit checks and 29 automated accessibility scans. Gallery tests cover inline opening, stable page position, a persistent close control, Escape, focus and the JavaScript-free path. The studio checks compare rendered Solid and Liquid Glass pixels on Map, Library and Settings and verify that each filled tab icon sits above its label. Both engines exercised 320px layouts and 200% text. Physical iPhone Safari was not tested.

The earlier guided-gallery export passed all 10 Python tests and 49 Chromium and WebKit checks, including 29 accessibility scans. The browser suite reported zero errors and zero accessibility violations.

## Prior capture set · 10 December 2026

The previous homepage showed a native prepared route, joystick and route planner.
All three captures come from build 108 on the iOS simulator with test data.
The interactive appearance studio still uses its own illustration. See the
[capture provenance](SCREENSHOTS.md) and [glass renderer](LIQUID-GLASS.md).

The route screenshot link refracts an original coastal diagram. At a 320px
viewport with text enlarged to 200%, the screenshot and its link occupy separate
rows. Full-size captures, pricing links, the setup guide and the official public
release remain accessible with JavaScript and CSS disabled.

The comparison lists Elsepin as free with no Elsepin account. AnyTo and iAnyGo
list recurring and lifetime plans. The comparison uses the vendors’ US stores
as checked on 10 December 2026. [iMyFone AnyTo](https://www.imyfone.com/location-changer/purchase/)
· [Tenorshare iAnyGo](https://www.tenorshare.com/purchase/buy-ianygo.html)

Ten Python export tests passed. The Chromium and WebKit browser suite passed
49 checks, including every full-size capture link, missing WebGL, keyboard
navigation, reduced motion, 320px layouts, 200% text and the illustrated studio.
The 29 axe scans reported zero violations. The browser report recorded zero
page errors or external requests. Playwright 1.65.2 drove the local static export.

A separate geometry check in both engines verified that the hero link clears the
phone at 14 viewport widths from 320px to 1440px. Chromium with WebGL2 rendered
the lens over the route line at 320px, 390px and 1440px. These are desktop
browser and simulator observations. Physical-device Safari and VoiceOver remain
unverified. Local previews are in `.build/website-qa/design-preview/` and the
browser report is in `.build/website-qa/verified-design/`.

# Website replacement — 15 November 2026

## Publication follow-up

The owner subsequently approved the website push/deployment and only copy edit
5 from the Humanizer proposals. Stop guidance now includes Wi-Fi, LocalDevVPN,
and the conditional wording "Connecting to another device’s Wi-Fi hotspot can
also work." Clearing uncertainty remains explicit. Matching guidance is in both
GitHub READMEs and the app. All other proposed Humanizer edits to website copy
were declined and are unchanged. Public release v2.6.0 was rechecked on GitHub
on 15 November; building test IPA 85 does not publish a new app release.

Publication evidence: website source `5802a90`; public export/README commit
`baa80f353a9e2e2e65307ad301fb0f09b9bf1850`. Render deploy
`dep-dbt0gvmi0phs73ebiovg` reached live on 15 November at 19:31:24 UTC for
the existing Elsepin static site. No hosting/billing configuration changed.
The full browser suite passed 47 checks with 29 axe scans and no violations or
browser errors. Website Python tests passed 9 with one Windows symlink skip.
Six live-site smoke checks passed, including opening/closing the preview,
choosing a pin, mobile layout and the approved Stop/clear wording. The mobile
guide screenshot was inspected. Evidence: `.build/website-qa/copy-approved/`.
Original font license text is preserved, including its upstream whitespace.

## Original local verification

Local website work only. No native source changes, IPA packaging, commit, push,
release, upload, or deployment. The preview ran locally.
The public Render URL still serves the previous website.

## What changed

The owner rejected the cream/green refinement and explicitly requested a full
replacement with a better map, scroll animation, glass styling, and a working
preview action. The replacement uses a full-screen illustrated city, Sora display
type, Manrope controls, deep blue surfaces, mint routes, and the approved icon.
Normal scrolling moves the map through three feature chapters. No scroll hijack,
autoplay sound, external map tiles, or perpetual animation loop was introduced.

Open preview now opens a native modal containing the existing live studio. It
preserves selected theme/icon/screen/pin, restores focus and page position, supports
Escape and two close buttons, and retains the studio's state when moved back into
the page. Three example pins, simulated teleport/stop, eight real palettes,
thirteen approved icons, and Map/Library/Settings illustrations are interactive.
Every simulated action is labeled and never accesses a real location engine.

Supporting guide, FAQ, privacy and error pages share the new design. Development
inventory is 2.6.1 build 84; public release metadata is separately verified as
2.6.0 on 14 November. Bloom is the native default; Glacier follows device mode.
Original icon PNGs and licenses are preserved. Font files are self-hosted with
their SIL licenses. Unused exploratory fonts are excluded from the export.

## Verification and evidence

- Python export/data-contract suite: **9 passed, 1 skipped**. Windows did not
  permit creating the symlink needed by that test. The builder still rejects
  symlink output, stale unallowlisted files and unexpected assets.
- JavaScript syntax check and `git diff --check`: passed.
- Main browser suite: **47 passed**, zero browser errors; **29 axe scans** found
  no violations. Chromium 159 and Playwright WebKit 27.2 were exercised through
  Playwright 1.65.1. All theme/icon choices, surfaces, screens, reset, pins,
  modal open/close and focus, scroll chapters, mobile menu/FAQ, reduced motion,
  JavaScript disabled, missing catalog and forced colors were tested.
- Screens covered desktop 1440px, 390px phone, 320px phone and 200% text. Actual
  screenshots were inspected. This caught a narrower-than-intended native dialog
  at large text; its explicit width, fixed padding and compact heading were fixed.
  Large-text library items use full-width text rather than narrow icon-side columns.
- After those corrections, **8 focused check groups passed** with **8 additional
  axe scans** and no violations/errors. These covered both engines at 1440/390px
  and 320px with 200% text, dialog width, pin/theme interactions, close/focus,
  settings reflow, both transparency preferences and setup-nav hover contrast.
  The helper initially used an incorrect hard-coded Glacier color; it was corrected
  to compare against the source-derived catalog. No app change was needed for that
  assertion. Earlier passing layout evidence was retained for the focused resume.
- The local load observation was 534,825 decoded resource bytes, 111ms DOMContentLoaded
  and zero recorded layout shift. These are local observations, not a production
  speed or network-performance claim. No external preview requests, storage,
  cookies, geolocation or analytics were observed.
- A fresh independent reviewer returned **ship for local user review**, with no
  material fixes in the seven supplied desktop/mobile/large-text captures.
  Its condition, the final focused regression check, has now passed. The named Impeccable reviewer
  role was unavailable; a fresh general agent performed the bounded review.

Main browser receipts: `.build/website-qa/rewrite-verified/browser-report.json`.
Final focused layout receipts: `.build/website-qa/rewrite-final/final-checks.json`.
Screenshots are deliberately outside the export:

- Before: `.build/website-qa/before/live-desktop.png`, `live-320.png`.
- After: `.build/website-qa/rewrite-final/desktop.png`, `mobile.png`.
- Preview: `dialog-desktop.png`, `dialog-mobile.png`, `dialog-large-top.png`.
- Sections: `story.png`, `studio.png`, `large-library.png` in the same final folder.
- Previous rejected refinement preserved in `.build/website-qa/refinement-snapshot/`.

## Design tooling and limits

Impeccable led the work; Emil, mobile-native and animate informed interaction and
layout decisions. Awwwards references included Flashquad's product-led focal point
and Telescope's clear visual chapters; their layouts were not copied. The Codebase
Memory transport was unavailable; relevant native facts were checked directly in
source, and the excluded website files were read directly.

One manual detector pass on the rewrite reported 16 static warnings. Small link
text and the setup-nav hover contrast were corrected. Remaining scoped-color and
logical-padding warnings were assessed against computed browser layouts and axe;
the diagram's location ring intentionally distinguishes a position marker. No
global detector settings or skill files were changed to hide findings.

Reduced-transparency mode is enabled on this Windows account. Its opaque panels
are an intentional fallback, not a glass rendering failure. The final visual
captures also exercise no-preference mode so the actual frosted surfaces can be
inspected. Reduced motion disables map transforms and uses a static story.

Windows WebKit is not physical iPhone Safari. Real iPhone VoiceOver/touch feel,
Safari chrome/keyboard resizing, production hosting and network performance have
not been tested. Browser preview success proves nothing about real pairing,
spoofing, battery or the native app's location engine. Before publication, recheck
the public release metadata and perform a brief real-phone website review.
