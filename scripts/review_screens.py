"""Make a local, chronological visual review from one or two native validation artifacts."""
import argparse
from html import escape
import json
from pathlib import Path
import re


def screens(directory, *, show_missing=False):
    root = directory / "attachments"
    manifest = root / "manifest.json"
    result = {}
    if not manifest.is_file():
        return result
    for test in json.loads(manifest.read_text(encoding='utf-8')):
        name = test["testIdentifier"].removesuffix("()")
        for item in test["attachments"]:
            file = root / item["exportedFileName"]
            if file.suffix.lower() not in (".png", ".jpg", ".jpeg"):
                continue
            if file.resolve().parent != root.resolve() or (not show_missing and not file.is_file()):
                raise ValueError(f"Invalid or missing screenshot in {name}")
            title = re.sub(r"_\d+_[a-fA-F0-9-]{36}\.\w+$", "", item["suggestedHumanReadableName"])
            result.setdefault(name, []).append((item.get("timestamp", 0), title, file,
                                                item.get("isAssociatedWithFailure", False)))
    for frames in result.values():
        frames.sort(key=lambda frame: frame[0])
    return result


def evidence(directory, *, show_missing=False):
    path = directory / "outcomes.json"
    outcomes = json.loads(path.read_text(encoding='utf-8')) if path.is_file() else {}
    selected = directory / "selected-tests.txt"
    if selected.is_file():
        for test in selected.read_text(encoding='utf-8').splitlines():
            outcomes.setdefault(test, [])
    return outcomes, screens(directory, show_missing=show_missing)


def render(current, previous=None, *, show_missing=False):
    """Keep missing captures and skipped tests visible even in a green workflow."""
    runs = [("First pass", evidence(previous, show_missing=show_missing))] if previous else []
    runs.append(("Recheck" if previous else "First pass", evidence(current, show_missing=show_missing)))
    names = dict.fromkeys(test for _, (outcomes, frames) in runs for test in [*outcomes, *frames])
    if not names:
        raise ValueError("No selected tests, outcomes or screenshots found")
    yield """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Elsepin simulator review</title>
<style>
body{font:16px system-ui;background:#f4f4f1;color:#222;margin:3vw}
h2{border-top:1px solid #aaa;padding-top:20px;font-size:19px;overflow-wrap:anywhere}
div{display:flex;gap:14px;flex-wrap:wrap}figure{margin:0;width:min(300px,92vw)}
img{width:100%;aspect-ratio:auto 440/956;object-fit:contain}figcaption{font-size:14px;overflow-wrap:anywhere}strong{color:#903314}
</style><h1>Elsepin simulator review</h1>
<p>Read each frame in order. What would you tap, what actually opens, and can you get back safely?
Check the labels, row edges, overlays and final state. Open a frame to inspect it at full size.</p>
<p>A passing test still needs visual review. A missing frame leaves the screen unverified.</p>"""
    for test in names:
        yield f"<h2>{escape(test)}</h2>"
        for label, (outcomes, frames) in runs:
            if test not in outcomes and test not in frames:
                yield f"<p>{label} · no run for this test</p>"
                continue
            history = outcomes.get(test, [])
            state = escape(" → ".join(history) or "no result")
            if history != ["passed"]:
                state = f"<strong>{state}</strong>"
            images = frames.get(test, [])
            count = sum(file.is_file() for _, _, file, _ in images)
            yield f"<p>{label} · {state} · {count} of {len(images)} screenshots available</p><div>"
            if not images:
                yield "<strong>Missing screen evidence</strong>"
            for n, (_, title, file, failed) in enumerate(images, 1):
                caption = escape(title)
                badge = "<strong>Failure · </strong>" if failed else ""
                if not file.is_file():
                    yield (f"<figure><strong>Missing screen evidence</strong>"
                           f"<figcaption>{badge}{n}. {caption}</figcaption></figure>")
                    continue
                src = file.resolve().as_uri()
                yield (f'<figure><a href="{src}"><img loading="lazy" decoding="async" src="{src}" alt="{caption}"></a>'
                       f'<figcaption>{badge}{n}. {caption}</figcaption></figure>')
            yield "</div>"
    yield "</html>"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("current", type=Path, help="Extracted simulator-validation-evidence directory")
    parser.add_argument("--previous", type=Path, help="First pass of the same flows")
    parser.add_argument("--show-missing", action="store_true",
                        help="Mark absent screenshots in place when XCTest exports an incomplete archive")
    args = parser.parse_args()
    print("\n".join(render(args.current, args.previous, show_missing=args.show_missing)))
