import contextlib
import io
import unittest

from scripts.check_widget_install import check_selections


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
