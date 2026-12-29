"""The tester must see omitted tests, incomplete evidence and failing attempts."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import review_screens as review


class ReviewTests(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.frames = self.root / "attachments"
        self.frames.mkdir()

    def manifest(self, paths):
        entries = []
        for name, time in paths:
            (self.frames / name).touch()
            entries.append(dict(exportedFileName=name, timestamp=time,
                                suggestedHumanReadableName=name, isAssociatedWithFailure=time == 2))
        (self.frames / "manifest.json").write_text(json.dumps([
            dict(testIdentifier="MapUITests/testMove()", attachments=entries)]))

    def test_chronological_images_only_with_unverified_and_partial_results(self):
        self.manifest([("second.png", 2), ("first<tap>.jpg", 1), ("tree.txt", 0)])
        (self.root / "selected-tests.txt").write_text("MapUITests/testMissing\n")
        (self.root / "outcomes.json").write_text(json.dumps({
            "MapUITests/testMove": ["failed", "passed"], "MapUITests/testGap": ["skipped"]}))
        page = "".join(review.render(self.root))
        self.assertLess(page.index("first&lt;tap&gt;"), page.index("second.png"))
        for text in ["failed → passed", "Failure", "skipped", "no result", "testMissing", "Missing screen evidence"]:
            self.assertIn(text, page)
        self.assertNotIn("tree.txt", page)
        self.assertEqual(page.count("<img "), 2)
        self.assertEqual(page.count('loading="lazy" decoding="async"'), 2)
        self.assertIn((self.frames / "first<tap>.jpg").resolve().as_uri(), page)

    def test_before_and_after_do_not_reuse_first_pass_as_recheck(self):
        self.manifest([("before.png", 1)])
        after = self.root / "recheck"
        after.mkdir()
        (after / "outcomes.json").write_text('{"MapUITests/testNew": ["passed"]}')
        page = "".join(review.render(after, self.root))
        self.assertIn("Recheck · no run", page)
        self.assertIn("First pass · no run", page)
        self.assertEqual(page.count("<img "), 1)

    def test_incomplete_capture_marks_holes_in_sequence_without_losing_evidence(self):
        self.manifest([("before.png", 1), ("missing<error>.jpeg", 2), ("after.png", 3)])
        (self.frames / "missing<error>.jpeg").unlink()
        page = "".join(review.render(self.root, show_missing=True))
        self.assertIn("2 of 3 screenshots available", page)
        self.assertLess(page.index("before.png"), page.index("Missing screen evidence"))
        self.assertLess(page.index("Missing screen evidence"), page.index("after.png"))
        self.assertIn("Failure · </strong>2. missing&lt;error&gt;.jpeg", page)
        self.assertEqual(page.count("<img "), 2)

    def test_empty_artifact_and_invalid_paths(self):
        with self.assertRaises(ValueError):
            list(review.render(self.root))
        self.manifest([("../outside.png", 1)])
        with self.assertRaises(ValueError):
            list(review.render(self.root, show_missing=True))
        with self.assertRaises(ValueError):
            list(review.render(self.root))
        self.manifest([("missing.png", 1)])
        (self.frames / "missing.png").unlink()
        with self.assertRaises(ValueError):
            list(review.render(self.root))
