"""Check the actual widget types and configuration lookups in an installed app."""
import json
from pathlib import Path
import sys


EXPECTED = {
    "ElsepinSavedWidget": ("SavedWidgetConfiguration", {"preset"}),
    "ElsepinLockWidget": ("LockShortcutConfiguration", {"destination", "routeAction", "showName"}),
    "ElsepinLocationWidget": ("LocationWidgetConfiguration", {"destination", "theme", "nameOnly"}),
    "ElsepinFavoriteWidget": ("FavoriteConfiguration", {"theme"}),
    "ElsepinLibraryWidget": ("ShortcutsConfiguration", {"theme", "layout"}),
}

# These selections are persisted by identifier. A valid intent signature alone
# does not establish that the app can resolve the same type as its extension.
SELECTIONS = {
    "ElsepinLocationWidget": ("destination", "WidgetPinEntity", "WidgetPinQuery"),
    "ElsepinSavedWidget": ("preset", "SavedWidgetEntity", "SavedWidgetQuery"),
}


def check_selections(doc, target):
    for widget, (field, entity, query) in SELECTIONS.items():
        intent, names = EXPECTED[widget]
        parameters = doc["actions"][intent]["parameters"]
        if len(parameters) != len(names) or {p["name"] for p in parameters} != names:
            raise ValueError(f"{target} cannot decode {intent} with the expected parameters")
        chosen = next(p for p in parameters if p["name"] == field)
        descriptor = doc["entities"][entity]
        lookup = doc["queries"][query]
        if (chosen["valueType"]["entity"]["wrapper"]["typeName"] != entity
                or lookup["entityType"] != entity or lookup["defaultQueryForEntity"] is not True
                or descriptor["defaultQueryIdentifier"] != lookup["fullyQualifiedIdentifier"]):
            raise ValueError(f"{target} cannot resolve {intent}.{field} using {entity} and {query}")
        print(target, intent, sorted(names), entity, query)


def inspect(ext):
    def metadata_for(bundle):
        return json.loads((bundle / "Metadata.appintents/extract.actionsdata").read_bytes())

    metadata = metadata_for(ext)
    check_selections(metadata_for(ext.parent.parent), "App")
    check_selections(metadata, "Widget")
    # Swift can inline short kind strings as machine instructions. Inspect
    # the deployed types and the actual Edit Widget parameters instead.
    binaries = [ext / "ElsepinActivity", *ext.glob("*.debug.dylib")]
    images = [path.read_bytes() for path in binaries]
    for kind, (intent, names) in EXPECTED.items():
        if not any(kind.encode() in image for image in images):
            raise ValueError(f"Missing installed widget type {kind}")
        actual = {p["name"] for p in metadata["actions"][intent]["parameters"]}
        if actual != names:
            raise ValueError(f"{intent} has unexpected options {actual}")
        print(kind, intent, sorted(actual))


if __name__ == "__main__":
    inspect(Path(sys.argv[1]))
