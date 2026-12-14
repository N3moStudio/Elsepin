#!/usr/bin/env python3
"""Frame the approved Elsepin simulator images for the website."""
from argparse import ArgumentParser
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
ASSETS = {
    "route": ("guided-13-prepared-route.png", "#808a86", "#242c2a"),
    "library": ("guided-10-library-saved.png", "#8c919b", "#262a33"),
    "planner": ("guided-12-planner.png", "#988d94", "#30282e"),
    "active-route": ("guided-11-active-route.png", "#7a899f", "#222a39"),
}

TEMPLATE = """<!doctype html>
<meta charset="utf-8">
<title>Elsepin simulator screenshot composition</title>
<style>
html, body { margin: 0; background: transparent; width: 720px; height: 1420px; }
.phone {
    position: absolute; inset: 31px 44px 45px;
    border-radius: 63px;
    background: linear-gradient(145deg, VAR_EDGE, VAR_BODY 23%, #121414 54%, VAR_EDGE 125%);
    box-shadow: 0 22px 34px -17px #0c111c88, 0 7px 15px -7px #0c111c66;
}
.phone::before {
    content: ""; position: absolute; inset: 2px;
    border: 1px solid #ffffff40; border-radius: 61px;
    box-shadow: inset 0 0 0 3px #15191aaa;
}
.screen {
    position: absolute; inset: 15px 14px;
    display: block; width: 604px; height: auto; border-radius: 47px;
    outline: 3px solid #131617;
}
.button {
    position: absolute; width: 5px; border-radius: 3px;
    background: linear-gradient(90deg, VAR_BODY, VAR_EDGE); z-index: -1;
}
.button-one { top: 220px; left: -4px; height: 44px; }
.button-two { top: 282px; left: -4px; height: 59px; }
.button-three { top: 354px; left: -4px; height: 59px; }
.button-four { top: 318px; right: -4px; height: 96px; }
</style>
<div class="phone">
    <div class="button button-one"></div><div class="button button-two"></div>
    <div class="button button-three"></div><div class="button button-four"></div>
    <img class="screen" src="capture.png" alt="Elsepin simulator screenshot">
</div>
"""


RENDER = r"""
const fs = require('node:fs');
const { chromium } = require('playwright');
const [systemChrome, document, screenshot, output, width, height] = process.argv.slice(1);

async function render() {
  const browser = await chromium.launch({ executablePath: systemChrome || undefined });
  try {
    const page = await browser.newPage({ viewport: { width: Number(width), height: Number(height) } });
    const image = 'data:image/png;base64,' + fs.readFileSync(screenshot).toString('base64');
    await page.setContent(fs.readFileSync(document, 'utf8').replace('capture.png', image));
    await page.evaluate(() => Promise.all([document.fonts.ready, ...Array.from(document.images, image => image.decode())]));
    const dimensions = await page.locator('.screen').evaluate(image => [image.naturalWidth, image.naturalHeight]);
    if (dimensions[0] !== 1206 || dimensions[1] !== 2622) {
      throw new Error('Unexpected simulator screenshot dimensions');
    }
    await page.screenshot({ path: output, omitBackground: true, timeout: 10000 });
  } finally {
    await browser.close();
  }
}

render().catch(error => { console.error(error.message); process.exitCode = 1; });
"""

def render(browser, page, source, output, size):
    subprocess.run([
        "node", "-e", RENDER, browser or "", str(page), str(source), str(output), *map(str, size),
    ], check=True, timeout=60)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Folder containing the original guided PNG captures")
    parser.add_argument("--output", type=Path, default=ROOT / "screenshots/readme")
    args = parser.parse_args()
    for filename, _, _ in ASSETS.values():
        if not (args.source / filename).is_file():
            parser.error(f"missing guided capture: {filename}")

    browser = next((path for name in ("chromium", "google-chrome") if (path := shutil.which(name))), None)
    converter = shutil.which("magick") or shutil.which("convert")
    if shutil.which("node") is None or converter is None:
        parser.error("install Node.js, Playwright with Chromium, and ImageMagick before rendering")

    with TemporaryDirectory() as work:
        stage = Path(work)
        for name, (filename, edge, body) in ASSETS.items():
            page = stage / "frame.html"
            page.write_text(TEMPLATE.replace("VAR_EDGE", edge).replace("VAR_BODY", body), encoding="utf-8")
            png = stage / f"{name}.png"
            render(browser, page, args.source / filename, png, (720, 1420))
            subprocess.run([
                converter, str(png), "-strip", "-quality", "92", "-define", "webp:method=6",
                str(stage / f"{name}.webp"),
            ], check=True)
        args.output.mkdir(parents=True, exist_ok=True)
        for name in ASSETS:
            shutil.copyfile(stage / f"{name}.webp", args.output / f"{name}.webp")


if __name__ == "__main__":
    main()
