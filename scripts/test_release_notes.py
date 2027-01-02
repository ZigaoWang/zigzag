#!/usr/bin/env python3
"""Tests for scripts/release-notes.py: python3 scripts/test_release_notes.py"""
import importlib.util, json, pathlib, subprocess, sys, tempfile, unittest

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

    def test_beta_download_matches_the_asset_before_github_truncation(self):
        for version in ("2.0.0-beta.1", "2.0.0-beta.2"):
            md = (self.run_notes(version) / "notes.md").read_text(encoding="utf-8")
            self.assertNotIn("DMG", md)
            self.assertIn(f"Zigzag-{version}.zip", md.split("Alpha feature", 1)[0])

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

    def app_file(self, version):
        file = pathlib.Path(self.tmp.name) / f"{version}.json"
        self.assertEqual(notes.write_app(version, "2.0.0", file, self.root), file.exists())
        return json.loads(file.read_text(encoding="utf-8")) if file.exists() else None

    def test_app_has_the_new_points_in_each_language(self):
        found = self.app_file("2.0.0-beta.2")
        self.assertEqual(found, {"version": "2.0.0-beta.2", "languages": {
            "en": {"title": "New in beta 2", "sections": [{"title": "New", "items": ["Gamma feature."]},
                                                          {"title": "Fixed", "items": ["Crash two."]}]},
            "de": {"title": "Neu in Beta 2", "sections": [{"title": "Neu", "items": ["Gamma."]}]}}})

    def test_app_has_no_file_without_new_points(self):
        # A first beta, a stable, a beta whose previous tag is missing, and one with nothing new.
        for version in ("2.0.0-beta.1", "2.0.0", "2.0.0-beta.4", "2.0.0-beta.3"):
            self.assertIsNone(self.app_file(version), version)

    def test_every_changelog_language_has_its_own_heading(self):
        files = (HERE.parent / "docs/i18n/changelog").glob("CHANGELOG.*.md")
        self.assertEqual({f.name[len("CHANGELOG."):-len(".md")] for f in files} | {"en"}, set(notes.WORDS))


class FitNotes(unittest.TestCase):
    def fit(self, *args):
        spec = importlib.util.spec_from_file_location("fit_notes", HERE / "fit-notes.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module.fit(*args)

    def test_notes_that_fit_are_left_alone(self):
        self.assertEqual(self.fit("### New\n- One.\n", "URL", 100), "### New\n- One.\n")

    def test_longer_notes_end_at_a_whole_point_and_link_to_the_rest(self):
        short = self.fit("### New\n- One.\n- Two.\n\n### Fixed\n- A longer point.\n", "URL", 40)
        self.assertEqual(short, "### New\n- One.\n- Two.\n\nThere's more than fits here: [the full changelog](URL) has every change.\n")


if __name__ == "__main__":
    unittest.main()
