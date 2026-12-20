#!/usr/bin/env python3
"""Tests for scripts/release-notes.py: python3 scripts/test_release_notes.py"""
import importlib.util, pathlib, subprocess, sys, tempfile, unittest

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("release_notes", HERE / "release-notes.py")
notes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notes)

BETA1 = """# Changelog

## [2.0.0] - 2026-01-01

Summary line.

### New
- Alpha feature.
- Beta   feature  stays.

### Fixed
- Crash one.
"""
BETA2 = """# Changelog

## [2.0.0] - 2026-01-01

Summary line.

### New
- Alpha feature.
- Beta feature stays.
- Gamma feature.

### Fixed
- Crash two.
"""
DE1 = "## [2.0.0] - 2026-01-01\n\n### Neu\n- Alpha.\n"
DE2 = "## [2.0.0] - 2026-01-01\n\n### Neu\n- Alpha.\n- Gamma.\n"


def git(root, *args):
    subprocess.run(["git", "-C", str(root), "-c", "user.name=t", "-c", "user.email=t@example.com", *args],
                   check=True, capture_output=True)


class ReleaseNotes(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name) / "repo"
        (self.root / "docs/i18n/changelog").mkdir(parents=True)
        git(self.root, "init", "-q")
        self.put(BETA1, DE1)
        git(self.root, "add", "."); git(self.root, "commit", "-qm", "one"); git(self.root, "tag", "v2.0.0-beta.1")
        self.put(BETA2, DE2)
        git(self.root, "add", "."); git(self.root, "commit", "-qm", "two"); git(self.root, "tag", "v2.0.0-beta.2")

    def tearDown(self):
        self.tmp.cleanup()

    def put(self, en, de):
        (self.root / "CHANGELOG.md").write_text(en, encoding="utf-8")
        (self.root / "docs/i18n/changelog/CHANGELOG.de.md").write_text(de, encoding="utf-8")

    def run_notes(self, version):
        out = pathlib.Path(self.tmp.name) / ("out-" + version)
        notes.write(version, "2.0.0", out, self.root)
        return out

    def test_since_has_only_new_bullets(self):
        out = self.run_notes("2.0.0-beta.2")
        md = (out / "notes.md").read_text(encoding="utf-8")
        head, full = md.split("## 2.0.0", 1)
        self.assertTrue(head.startswith("## New in beta 2\n"))
        self.assertIn("- Gamma feature.", head)
        self.assertIn("- Crash two.", head)
        self.assertNotIn("Alpha feature", head)
        self.assertNotIn("Beta feature", head)
        self.assertIn("- Alpha feature.", full)
        self.assertIn("Full changelog: https://zigzagbrowser.com/release-notes", md)
        fragment = (out / "updates/Zigzag-2.0.0-beta.2.html").read_text(encoding="utf-8")
        self.assertLess(fragment.index("New in beta 2"), fragment.index("Alpha feature"))
        de = (out / "updates/Zigzag-2.0.0-beta.2.de.html").read_text(encoding="utf-8")
        self.assertIn("Neu in Beta 2", de)
        self.assertIn("Vollständiges Änderungsprotokoll", de)
        self.assertEqual(de.count("<li>"), 3)
        self.assertIn("<li>Gamma.</li>", de.split("2.0.0</h2>")[0])

    def test_first_beta_has_none(self):
        out = self.run_notes("2.0.0-beta.1")
        self.assertNotIn("New in beta", (out / "notes.md").read_text(encoding="utf-8"))
        self.assertNotIn("New in beta", (out / "updates/Zigzag-2.0.0-beta.1.html").read_text(encoding="utf-8"))

    def test_missing_previous_tag_has_none(self):
        out = self.run_notes("2.0.0-beta.4")
        self.assertNotIn("New in beta", (out / "notes.md").read_text(encoding="utf-8"))

    def test_stable_is_unchanged(self):
        # The script as it was before beta notes (commit 5dc971435), run on the same input.
        old = subprocess.run(["git", "-C", str(HERE.parent), "show", "5dc971435:scripts/release-notes.py"],
                             capture_output=True, text=True, check=True).stdout
        (pathlib.Path(self.tmp.name) / "old_notes.py").write_text(old, encoding="utf-8")
        spec = importlib.util.spec_from_file_location("old_notes", pathlib.Path(self.tmp.name) / "old_notes.py")
        before = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(before)
        was = pathlib.Path(self.tmp.name) / "was"
        before.write("2.0.0", "2.0.0", was, self.root)
        now = self.run_notes("2.0.0")
        files = sorted(p.relative_to(was) for p in was.rglob("*") if p.is_file())
        self.assertTrue(files)
        for f in files:
            self.assertEqual((now / f).read_bytes(), (was / f).read_bytes(), str(f))
        self.assertEqual(sorted(p.relative_to(now) for p in now.rglob("*") if p.is_file()), files)


if __name__ == "__main__":
    unittest.main()
