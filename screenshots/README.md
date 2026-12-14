# Elsepin screenshots

The covers show a prepared route and a trip in progress. The gallery shows the map, route planner, Favorites, and active trip. Each screenshot opens within its card. The images come from native iPhone UI journeys using sample places. Keep device, test and build provenance in this developer inventory.

| Gallery file | Source capture | Contents |
| --- | --- | --- |
| `readme/route.webp` | `guided-13-prepared-route.png` | A route prepared on the map |
| `readme/planner.webp` | `guided-12-planner.png` | The route planner and its stops |
| `readme/active-route.webp` | `guided-11-active-route.png` | An active trip with turn instructions and playback controls |
| `readme/library.webp` | `guided-10-library-saved.png` | Favorite pins and a saved route in Library |

To reproduce, put the four original 1206 × 2622 PNG files together and run the following from the repository root. The renderer uses Node.js with Playwright, Chromium and ImageMagick. Set `NODE_PATH` to the directory containing Playwright if it is installed outside this project.

```sh
python3 scripts/compose_website_screenshots.py /path/to/guided-captures
python3 website/build.py
```

The renderer places each capture within a graphite device frame and exports a transparent 720 × 1420 WebP. It preserves native text, map attribution, and screen contents. Use `scripts/compose_store_screenshots.cjs` for the separate App Store set.

## Verified capture

[GitHub Actions run 48684802655](https://github.com/HonorableLordFishy/Elsepin/actions/runs/48684802655) captured Elsepin 2.6.1 (116) on an iPhone 17 simulator running iOS 27.2, from commit `40086a2a244327e12919a6330f092adf99592da6`. Favorites is the first Library tab. The active route uses short sample place names. Original capture SHA-256 values follow.

- `guided-10-library-saved.png` · `db88feed70f8afba44c6b5ff1c8dd1f8e4299a9ae93c4831ddf20a1caafbab76`
- `guided-11-active-route.png` · `f115327a6586fd98fe9ce02e6b111ec124279d478eea907a8c1e1480fbdaf56d`
- `guided-12-planner.png` · `19a60cc09b3746050877e68b85318994146bb5c36ee6f3808a1233537efbb66f`
- `guided-13-prepared-route.png` · `0729051c1f7a3ac8a7e2181b24ad14048c4004092a244cea2f2096cd7860bf68`

## Artwork and packaging

The README uses two layouts for desktop and phone. Each uses the same
two simulator images. The covers and navigation artwork are subject to
the [brand terms](../NEW-ADDITIONS-LICENSE.md). The screenshots use
sample destinations. Keep map attribution visible.

The three full-size posters and the wide preview are preserved here.
The original [poster tool](https://github.com/HonorableLordFishy/Elsepin/blob/b5632fc567b81ab9197844804a3640827df6fae8/scripts/compose_store_screenshots.cjs)
uses assets in the historical website tree. The app repository does not
include the gallery archive or website implementation.
