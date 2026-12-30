import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest

from scripts.check_widget_install import EXPECTED, check_selections, inspect


def configuration():
    doc = {"actions": {}, "entities": {}, "queries": {}}
    for intent, field, kind, query, other in (
            ("LocationWidgetConfiguration", "destination", "WidgetPinEntity", "WidgetPinQuery", ["nameOnly", "theme"]),
            ("SavedWidgetConfiguration", "preset", "SavedWidgetEntity", "SavedWidgetQuery", [])):
        field_type = {"entity": {"wrapper": {"typeName": kind}}}
        fields = [{"name": field, "valueType": field_type}] + [{"name": label} for label in other]
        doc["actions"][intent] = {"parameters": fields}
        doc["entities"][kind] = {"defaultQueryIdentifier": "Host." + query}
        doc["queries"][query] = {"entityType": kind, "defaultQueryForEntity": True,
                                 "fullyQualifiedIdentifier": "Host." + query}
    return doc


class WidgetInstallTests(unittest.TestCase):
    def test_release_bundle_needs_valid_lookups_in_each_target(self):
        with tempfile.TemporaryDirectory() as directory, contextlib.redirect_stdout(io.StringIO()):
            app = Path(directory) / "Elsepin.app"
            extension = app / "PlugIns/ElsepinActivity.appex"

            def write(bundle, metadata):
                file = bundle / "Metadata.appintents/extract.actionsdata"
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text(json.dumps(metadata))

            host = configuration()
            widgets = configuration()
            for intent, fields in EXPECTED.values():
                widgets["actions"].setdefault(intent, {"parameters": [{"name": key} for key in fields]})
            write(app, host)
            write(extension, widgets)
            binary = extension / "ElsepinActivity"
            binary.write_bytes(b"\0".join(name.encode() for name in EXPECTED))
            inspect(extension)
            for target, metadata, label in ((app, host, "App"), (extension, widgets, "Widget")):
                with self.subTest(target=label):
                    broken = json.loads(json.dumps(metadata))
                    broken["entities"]["WidgetPinEntity"]["defaultQueryIdentifier"] = "Other.Query"
                    write(target, broken)
                    with self.assertRaisesRegex(ValueError, label + " cannot resolve"):
                        inspect(extension)
                    write(target, metadata)
            binary.write_bytes(b"ElsepinSavedWidget")
            with self.assertRaisesRegex(ValueError, "Missing installed widget type"):
                inspect(extension)

    def test_configuration_and_entity_match(self):
        with contextlib.redirect_stdout(io.StringIO()) as output:
            check_selections(configuration(), "App")
        for query in ("WidgetPinQuery", "SavedWidgetQuery"):
            self.assertIn(query, output.getvalue())

    def test_visible_field_cannot_replace_a_registered_query(self):
        for query in ("WidgetPinQuery", "SavedWidgetQuery"):
            for key, invalid in (("entityType", "Other"), ("defaultQueryForEntity", False),
                                 ("fullyQualifiedIdentifier", "Elsewhere." + query)):
                doc = configuration()
                doc["queries"][query][key] = invalid
                with self.subTest(query=query, key=key), contextlib.redirect_stdout(io.StringIO()):
                    with self.assertRaisesRegex(ValueError, "cannot resolve"):
                        check_selections(doc, "App")

    def test_rejects_wrong_picker_and_incomplete_location_options(self):
        doc = configuration()
        fields = doc["actions"]["LocationWidgetConfiguration"]["parameters"]
        fields[0]["valueType"]["entity"]["wrapper"]["typeName"] = "SavedWidgetEntity"
        with self.assertRaisesRegex(ValueError, "cannot resolve"):
            check_selections(doc, "Widget")
        fields.pop(1)
        with self.assertRaisesRegex(ValueError, "cannot decode"):
            check_selections(doc, "Widget")
