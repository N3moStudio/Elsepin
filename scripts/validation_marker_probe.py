"""Opt into a generated simulator probe; normal validation uses production sources."""
from pathlib import Path

ANCHOR = "                    MarkerUsageSegments(selection: $usage)"
BACKGROUND = '''
        .background(ValidationMarkerPickerProbe(usage: usage, selection: $usage)
            .allowsHitTesting(false).accessibilityHidden(true))'''
GUARD = '''#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Marker probe sources are simulator validation only")
#endif
'''


def marker_probe_enabled(environment):
    value = environment.get("ELSEPIN_MARKER_PICKER_PROBE", "0")
    if value not in {"0", "1"}:
        raise ValueError("ELSEPIN_MARKER_PICKER_PROBE must be 0 or 1")
    return value == "1"


def marker_probe_sources(root: Path, *, enabled: bool = False):
    if not enabled:
        return [], []
    relative = "Features/Settings/MarkerAppearanceSettings.swift"
    source = (root / "Elsepin" / relative).read_text(encoding="utf-8")
    if source.count(ANCHOR) != 1:
        raise ValueError("Appearance marker picker changed; review the passive validation probe")
    output = root / ".build/validation/MarkerAppearanceSettings.swift"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(GUARD + source.replace(ANCHOR, ANCHOR + BACKGROUND, 1), encoding="utf-8")
    return [relative], [{"path": ".build/validation/MarkerAppearanceSettings.swift"}]
