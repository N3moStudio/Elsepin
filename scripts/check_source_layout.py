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


def main():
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
