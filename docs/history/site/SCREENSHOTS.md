# Website screenshot sources

[Project history](../README.md) · Original website notes · [Website terms](../../../NEW-ADDITIONS-LICENSE.md)

The hero shows a prepared route and the route planner. The gallery shows the map, route planner, Favorites, and active trip. Each screenshot opens within its card. The images come from native iPhone UI journeys using sample places. Keep device, test and build provenance in this developer inventory.

| Website asset | Source capture | Contents |
| --- | --- | --- |
| `public/screenshots/route.webp` | `guided-13-prepared-route.png` | A route prepared on the map |
| `public/screenshots/planner.webp` | `guided-12-planner.png` | The route planner and its stops |
| `public/screenshots/active-route.webp` | `guided-11-active-route.png` | An active trip with turn instructions and playback controls |
| `public/screenshots/library.webp` | `guided-10-library-saved.png` | Favorite pins and a saved route in Library |

To reproduce, put the four original 1206 × 2622 PNG files together and run the following from the repository root. The renderer uses Node.js with Playwright, Chromium and ImageMagick. Set `NODE_PATH` to the directory containing Playwright if it is installed outside this project.

```sh
python3 scripts/compose_website_screenshots.py /path/to/guided-captures
python3 website/build.py
```

The renderer places each capture within a graphite device frame and exports a transparent 720 × 1420 WebP. It preserves native text, map attribution, and screen contents. Use `scripts/compose_store_screenshots.cjs` for the separate App Store set.

## Verified capture

[GitHub Actions run 48684802655](../runs-2026-12.md#run-48684802655) captured Elsepin 2.6.1 (116) on an iPhone 17 simulator running iOS 27.2, from commit `40086a2a244327e12919a6330f092adf99592da6`. Favorites is the first Library tab. The active route uses short sample place names. Original capture SHA-256 values follow.

- `guided-10-library-saved.png` · `db88feed70f8afba44c6b5ff1c8dd1f8e4299a9ae93c4831ddf20a1caafbab76`
- `guided-11-active-route.png` · `f115327a6586fd98fe9ce02e6b111ec124279d478eea907a8c1e1480fbdaf56d`
- `guided-12-planner.png` · `19a60cc09b3746050877e68b85318994146bb5c36ee6f3808a1233537efbb66f`
- `guided-13-prepared-route.png` · `0729051c1f7a3ac8a7e2181b24ad14048c4004092a244cea2f2096cd7860bf68`

## App Store and GitHub exports

The standalone PNGs in `screenshots/` are 1320 × 2868 and share one continuous ribbon. Use `screenshots/github-screenshot-strip.jpg` for the three-panel GitHub preview.

Run the `native-polish` focus of Validate Elsepin and download the `Elsepin-product-screenshots` artifact. The dedicated capture mode uses sample data and hides diagnostic chrome at capture time. Keep test/build provenance in the run record. Map attribution stays in the native screenshots.

Render from the three clean captures with a Node environment containing Playwright and Sharp.

```sh
node scripts/compose_store_screenshots.cjs \
  --route app-screens/guided-13-prepared-route.png \
  --planner app-screens/guided-12-planner.png \
  --library app-screens/guided-10-library-saved.png \
  --output screenshots
```

The three headlines describe actions visible in the app. The artwork omits prices, ratings, awards, and build labels. Apple accepts the portrait export size for 6.9-inch displays. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
