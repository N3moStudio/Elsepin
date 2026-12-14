"""Check the app repository boundary and the README at a fresh checkout."""
from html.parser import HTMLParser
import json
from pathlib import Path
import re
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]


class Assets(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links = []

    def handle_starttag(self, tag, attrs):
        for key, value in attrs:
            if key in {"href", "src", "srcset"} and value:
                self.links.append(value)


def check_history():
    """Keep historical runs reachable without the former repository."""
    history = ROOT / "docs/history"
    pages = [*ROOT.glob("*.md"), *(ROOT / "docs").rglob("*.md"),
             *(ROOT / "screenshots").rglob("*.md")]
    anchors = {}
    for target in history.rglob("*.md"):
        headings = re.findall(r"^#{1,6} (.+)$", target.read_text(encoding="utf-8"), re.M)
        anchors[target] = {re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-")
                           for h in headings}
    count = 0
    for page in pages:
        body = page.read_text(encoding="utf-8").split("\n````", 1)[0]
        for link in re.findall(r"\]\(([^)\n]+)\)", body):
            url = urlsplit(link)
            if url.scheme or url.netloc:
                continue
            target = (page.parent / url.path).resolve() if url.path else page
            if history not in page.parents and history not in target.parents:
                continue
            if not target.is_relative_to(ROOT) or not target.exists():
                raise ValueError(f"Broken history link in {page.name}: {link}")
            if url.fragment and history in target.parents:
                if url.fragment not in anchors.get(target, set()):
                    raise ValueError(f"Missing history section in {page.name}: {link}")
            count += 1

    archive = json.loads((history / "actions.json").read_text(encoding="utf-8"))
    runs = archive["runs"]
    ids = {run["id"] for run in runs}
    if len(runs) != 434 or len(ids) != len(runs):
        raise ValueError("The December 2026 archive must retain all 434 distinct runs")
    for run in runs:
        month = history / f"runs-{run['created_at'][:7]}.md"
        if f"run-{run['id']}" not in anchors.get(month, set()):
            raise ValueError(f"Missing workflow run {run['id']} in {month.name}")
    print(f"Checked {count} history links and {len(ids)} archived workflow runs.")


def main():
    check_history()
    paths = Assets()
    body = (ROOT / "README.md").read_text(encoding="utf-8")
    paths.feed(body)
    refs = paths.links + re.findall(r"\]\(([^)]+)\)", body)
    for ref in refs:
        url = urlsplit(ref)
        if url.scheme or url.netloc:
            if url.scheme != "https" or not url.netloc:
                raise ValueError(f"Use HTTPS in the README for {ref}")
            continue
        target = (ROOT / url.path).resolve()
        if not target.is_relative_to(ROOT) or not target.exists():
            raise FileNotFoundError(ref)
    inventory = json.loads((ROOT / "Brand/product.json").read_text(encoding="utf-8"))
    names = {"N3moStudio/Elsepin-Releases", "N3moStudio/Elsepin"}
    if inventory["repositoryID"] != 1435164582 or inventory["sourceRepository"] not in names:
        raise ValueError("Unexpected source repository")
    if inventory["releaseRepository"] != inventory["sourceRepository"]:
        raise ValueError("Use the same repository for source and releases")
    for project in ("project.yml", "project.tunnel-check.yml"):
        if "website/" in (ROOT / project).read_text(encoding="utf-8"):
            raise ValueError(f"Keep the website out of the app targets in {project}")
    print(f"Checked {len(refs)} README links and the app repository layout.")


if __name__ == "__main__":
    main()
