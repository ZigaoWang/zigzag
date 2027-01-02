#!/usr/bin/env python3
"""The release notes for the update window and the GitHub release, from CHANGELOG.md and its translations in
docs/i18n/changelog.

Usage: scripts/release-notes.py VERSION PLANNED OUT
       scripts/release-notes.py --app VERSION PLANNED FILE

Writes, for the version being released (a beta uses the section of the version it leads up to, PLANNED):
- OUT/updates/Zigzag-VERSION.html: the English notes, which generate_appcast embeds in the feed.
- OUT/updates/Zigzag-VERSION.<code>.html for each translation that has the version, and .en.html beside them:
  generate_appcast links each with xml:lang, and Sparkle shows the one in the app's language (English for any other).
  The code is the ISO 639 one generate_appcast knows: zh for zh-Hans, pt for pt-BR. Traditional Chinese has no code
  of its own there, so it gets the Simplified Chinese notes, as macOS matches zh-Hant to zh.
- OUT/notes.md: the English notes as Markdown, for `gh release create --notes-file`.

A beta after the first also gets "New in beta N" on top of each of these: the bullets in the planned version's section
that weren't in it at the previous beta's tag, under the same headings, then the whole section as before and a link
to the full changelog. Bullets are compared by their text with whitespace collapsed, so a reworded bullet counts as
new, and a removed one isn't listed. Stable notes are unchanged.

--app writes only FILE, before the app is built: the same new points in every language, as JSON, for the app's own
What's New window (Zigzag/Window/WhatsNew.swift), which has the changelogs but no git tags. It writes nothing for a
stable version, a first beta, a missing tag or nothing new.

Run by scripts/release.sh; it reads nothing else and touches nothing outside OUT or FILE, so it can be run on its own.
"""
import html, json, pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
STYLE = ("<style>:root{color-scheme:light dark}body{font:13px -apple-system,sans-serif;margin:0 4px}"
         "h3{font-size:13px;margin:14px 0 6px}ul{margin:0;padding-left:18px}li{margin:4px 0;line-height:1.4}"
         "p{margin:10px 0 0;line-height:1.4}</style>")


# The since section's heading and the changelog link, in each language. Only the app's What's New uses zh-Hant.
WORDS = {
    "en": ("New in beta {n}", "Full changelog"),
    "de": ("Neu in Beta {n}", "Vollständiges Änderungsprotokoll"),
    "es": ("Novedades de la beta {n}", "Registro de cambios completo"),
    "fr": ("Nouveautés de la bêta {n}", "Journal complet des modifications"),
    "it": ("Novità della beta {n}", "Changelog completo"),
    "ja": ("ベータ{n}の新機能", "変更履歴の全文"),
    "ko": ("베타 {n}의 새로운 기능", "전체 변경 내역"),
    "nl": ("Nieuw in beta {n}", "Volledige changelog"),
    "pl": ("Nowości w becie {n}", "Pełna lista zmian"),
    "pt-BR": ("Novidades da beta {n}", "Registro de alterações completo"),
    "ru": ("Новое в бета-версии {n}", "Полный список изменений"),
    "tr": ("Beta {n} sürümündeki yenilikler", "Tam değişiklik günlüğü"),
    "zh-Hans": ("测试版 {n} 的新内容", "完整更新日志"),
    "zh-Hant": ("Beta {n} 的新內容", "完整更新日誌"),
}
SITE = "https://zigzagbrowser.com"


def notes_url(language):
    return f"{SITE}/{language.lower()}/release-notes/" if language != "en" else f"{SITE}/release-notes"


def section(text, version):
    """A version's summary lines and its sections, each a heading and its points: ([], []) when it has none."""
    sections, summary, inside = [], [], False
    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("## "):
            if inside: break
            inside = line.startswith(f"## [{version}]")
        elif inside and line.startswith("### "): sections.append((line[4:], []))
        elif inside and line.startswith("- ") and sections: sections[-1][1].append(line[2:])
        # A line of prose under the version's heading, before its first section, is its summary.
        elif inside and line and not sections and not line.startswith(("#", "<!--")): summary.append(line)
    return summary, sections


def previous_text(root, path, tag):
    """A file as it was at a tag, or None when the tag or the file isn't there."""
    run = subprocess.run(["git", "-C", str(root), "show", f"{tag}:{path}"], capture_output=True, text=True, encoding="utf-8")
    return run.stdout if run.returncode == 0 else None


def new_since(sections, old_sections):
    """The points of sections that old_sections doesn't have, by their text, under the same headings."""
    seen = {" ".join(i.split()) for _, items in old_sections for i in items}
    fresh = [(t, [i for i in items if " ".join(i.split()) not in seen]) for t, items in sections]
    return [(t, items) for t, items in fresh if items]


def since_beta(root, path, planned, beta, sections):
    """The new points since the previous beta of planned, or [] for a first beta, a missing tag or nothing new."""
    if not beta or beta < 2: return []
    old = previous_text(root, path, f"v{planned}-beta.{beta - 1}")
    if old is None: return []
    old_summary, old_sections = section(old, planned)
    return new_since(sections, old_sections) if old_sections else []


def beta_number(version, planned):
    """2 for 1.1.0-beta.2 leading up to 1.1.0, None for a stable version."""
    m = re.fullmatch(re.escape(planned) + r"-beta\.(\d+)", version)
    return int(m.group(1)) if m else None


def app_notes(version, planned, root=ROOT):
    """What's New's points since the previous beta: a heading and sections for each language, or None without any."""
    beta = beta_number(version, planned)
    paths = {"en": "CHANGELOG.md"}
    for file in sorted((root / "docs" / "i18n" / "changelog").glob("CHANGELOG.*.md")):
        paths[file.name[len("CHANGELOG."):-len(".md")]] = f"docs/i18n/changelog/{file.name}"
    languages = {}
    for language, path in paths.items():
        _, sections = section((root / path).read_text(encoding="utf-8"), planned)
        since = since_beta(root, path, planned, beta, sections)
        languages[language] = {"title": WORDS.get(language, WORDS["en"])[0].format(n=beta),
                               "sections": [{"title": t, "items": items} for t, items in since]}
    if not any(notes["sections"] for notes in languages.values()): return None
    return {"version": version, "languages": languages}


def write_app(version, planned, file, root=ROOT):
    """Writes the app's file when there are new points; True when it did."""
    found = app_notes(version, planned, root)
    if found is None: return False
    pathlib.Path(file).write_text(json.dumps(found, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    return True


def body(summary, sections, since=None, language="en", beta=None, planned=""):
    if since:
        heading, link = WORDS.get(language, WORDS["en"])
        h2 = '<h2 style="font-size:15px;margin:16px 0 6px">'
        return (f"{h2}{html.escape(heading.format(n=beta))}</h2>" + body([], since) + f"{h2}{html.escape(planned)}</h2>"
                + body(summary, sections) + f'<p><a href="{notes_url(language)}">{html.escape(link)}</a></p>')
    return "".join(f"<p>{html.escape(s)}</p>" for s in summary) + "".join(
        f"<h3>{html.escape(t)}</h3><ul>" + "".join(f"<li>{html.escape(i)}</li>" for i in items) + "</ul>"
        for t, items in sections)


def page(lang, summary, sections, since=None, beta=None, planned=""):
    """A whole page, for a linked file: served on its own, it says it's UTF-8 rather than leave it to the server."""
    return (f'<!doctype html><html lang="{lang}"><head><meta charset="utf-8">{STYLE}</head>'
            f"<body>{body(summary, sections, since, lang, beta, planned)}</body></html>")


def write(version, planned, out, root=ROOT):
    out = pathlib.Path(out)
    (out / "updates").mkdir(parents=True, exist_ok=True)
    summary, sections = section((root / "CHANGELOG.md").read_text(encoding="utf-8"), planned)
    if not sections: sys.exit(f"CHANGELOG.md has no notes for {planned}")
    beta = beta_number(version, planned)
    since = since_beta(root, "CHANGELOG.md", planned, beta, sections)
    # A fragment, without <body>: generate_appcast embeds it as the update's description.
    (out / "updates" / f"Zigzag-{version}.html").write_text(STYLE + body(summary, sections, since, "en", beta, planned), encoding="utf-8")
    translated = []
    for file in sorted((root / "docs" / "i18n" / "changelog").glob("CHANGELOG.*.md")):
        language = file.name[len("CHANGELOG."):-len(".md")]
        # One file per code: zh-Hans has zh, so zh-Hant has none.
        if language == "zh-Hant":
            continue
        code = language.split("-")[0]
        t_summary, t_sections = section(file.read_text(encoding="utf-8"), planned)
        if not t_sections:
            print(f"Warning: {file.relative_to(root)} has no notes for {planned}; the update window shows English in {language}.",
                  file=sys.stderr)
            continue
        t_since = since_beta(root, f"docs/i18n/changelog/{file.name}", planned, beta, t_sections)
        (out / "updates" / f"Zigzag-{version}.{code}.html").write_text(
            page(language, t_summary, t_sections, t_since, beta, planned), encoding="utf-8")
        translated.append((code, language))
    if translated:
        # English gets a link of its own too, or Sparkle would show a translation to everyone else.
        (out / "updates" / f"Zigzag-{version}.en.html").write_text(page("en", summary, sections, since, beta, planned), encoding="utf-8")
    def points(groups, mark):
        return "\n\n".join(f"{mark} {t}\n" + "\n".join(f"- {i}" for i in items) for t, items in groups)
    md = "".join(f"{s}\n\n" for s in summary) + points(sections, "##")
    link = f"Every version's notes: {SITE}/release-notes\n"
    if beta is not None:
        install = (f"Download `Zigzag-{version}.zip` from Assets, unzip it, and drag Zigzag to Applications. "
                   "Requires macOS 15.4 or later.")
        md = install + "\n\n" + md
    else:
        md += "\n\nDownload the DMG, open it, and drag Zigzag to Applications. Requires macOS 15.4 or later. Updates install automatically."
    if since:
        md = (f"## {WORDS['en'][0].format(n=beta)}\n\n" + points(since, "###") + f"\n\n## {planned}\n\n" + md)
        link = f"{WORDS['en'][1]}: {SITE}/release-notes\n"
    md += "\n\n" + link
    (out / "notes.md").write_text(md, encoding="utf-8")
    return [language for _, language in translated]


if __name__ == "__main__":
    if len(sys.argv) == 5 and sys.argv[1] == "--app":
        if not write_app(*sys.argv[2:5]): print(f"Nothing new since an earlier beta for What's New in {sys.argv[2]}.")
    elif len(sys.argv) == 4: write(*sys.argv[1:4])
    else: sys.exit(__doc__)
