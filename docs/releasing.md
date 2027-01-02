# Releasing Zigzag

How versions are numbered, how a version moves from beta to stable, and what has to be true at each step.

Most regressions so far broke on Macs set up unlike the maintainer's: a system proxy, an older macOS, an extension's
other build, a different trackpad. The steps below are there to catch those before everyone gets them.

## Version numbers

Zigzag uses semantic versions, `MAJOR.MINOR.PATCH`:

- **Patch** (1.0.1): bug fixes only. No new features, no new settings, no new strings unless a fix needs one.
- **Minor** (1.1.0): new features and improvements, every few weeks. Most releases are minors.
- **Major** (2.0.0): a deliberate overhaul. Rare; there's no schedule for it.

Before a stable version, its betas are `1.1.0-beta.1`, `beta.2` and so on, on the beta feed (Settings › General › Beta
updates). Increment `CURRENT_PROJECT_VERSION` in `project.yml` for every build that ships, including the move
from the last beta to stable. Before publishing, `scripts/release.sh` checks that the build number exceeds every
build on both live feeds. It also compares iCloud record types with the last stable tag. Betas use the production
database too, so deploy any schema changes before publishing either channel.

## Channels

A version goes beta, then release candidate, then stable. Each step has a gate.

### Beta

A beta can go out when:

- `scripts/test.sh` passes in full, its performance budgets too (docs/performance.md).
- The Release build compiles. To check it without signing or publishing, run
  `xcodebuild -project Zigzag.xcodeproj -scheme Zigzag -configuration Release -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build`.
- `python3 scripts/check-strings.py` passes: every shipped language has every string and its release notes.
- The version's section in `CHANGELOG.md` lists every user-facing change, with its issue link, and every translated
  changelog under `docs/i18n/changelog` has the same items.
- The ad blocking lists are at most two weeks old: `scripts/update_blocklists.sh` refreshes them, and
  `scripts/release.sh` warns when they're older. Newer lists can break a site, so they go out in a beta before a stable.

Betas can take features. When ready to publish, `scripts/release.sh --beta N` signs and notarizes the app,
uploads the ZIP and notes, updates the beta feed, pushes the beta tag and creates a GitHub prerelease with
the ZIP attached. The stable feed, DMG and Homebrew cask stay unchanged.

From beta 2 on, a beta's notes (update window, GitHub pre-release and What's New in the app) start with "New in beta N": the points in the
version's section that weren't in it at the previous beta's tag (`v1.1.0-beta.N-1`), under the same headings, then the
whole section and a link to the full changelog. Points are compared by their text, so a reworded point shows as new,
and a removed one isn't listed. For beta 1, a missing tag or no new points, the notes are the whole section only. Stable notes
don't change. `python3 scripts/test_release_notes.py` tests it.

The app has no git tags to compare with, so `scripts/release.sh --beta N` runs `scripts/release-notes.py --app` before
it builds and puts the result in the app as `BetaNotes.json`, every language in one file. The release stops if the app
it exported doesn't have it. Any other build has an empty file there, and What's New shows the whole section only. Its
link to every version's notes is the All Release Notes button it always has.

### Release candidate

The release candidate is the last beta, and it takes only fixes. Cut it when:

- Betas of this version have been out for a full week with no new regression reported (no new issue labeled
  `regression` in that week).
- No open issue labeled `regression` or `severity: critical` is left in the milestone.

Then the quiet period starts: at least 3 days in which the release candidate takes nothing except fixes for
regressions found in it. A fix during the quiet period is a new release candidate, and the 3 days start again.

### Stable

Stable ships after the quiet period, when:

- The [pre-stable checklist](release-checklist.md) passes, written down in the release's milestone or tracking issue.
- Updating was tried from the previous stable, not only from the last beta, and data from older versions still loads.
- iCloud record types haven't changed since the last stable, or the CloudKit schema is deployed to Production.
  `scripts/release.sh` checks this and stops; once deployed, run it with `CLOUDKIT_SCHEMA_DEPLOYED=1`.

`scripts/release.sh --publish` writes the stable item with Sparkle's phased rollout
(`sparkle:phasedRolloutInterval` of 86400 seconds): Macs are split into 7 groups, and one more group gets the update
each day, so everyone has it after about a week. Someone who picks Check for Updates gets it right away. Betas don't
phase. The script also copies the stable feed to the beta channel if the beta targets this version or an older one.

A stable release needs a separate GitHub step. Tag the published commit as `vX.Y.Z` and push the tag.
Create the GitHub release with `build/release/Zigzag-X.Y.Z.dmg` and `build/release/updates/Zigzag-X.Y.Z.zip`.
To fit the notes within GitHub's limit, replace `X.Y.Z` with the stable version and use the resulting
`github-notes.md` for the release.

```sh
python3 scripts/fit-notes.py build/release/notes.md \
  https://github.com/ZigaoWang/zigzag/blob/vX.Y.Z/CHANGELOG.md > build/release/github-notes.md
```

`scripts/release.sh --publish` updates the cask in a local Homebrew tap checkout if present. Push that commit
only after the GitHub release is live, since the cask downloads its DMG there.

The website lists only tagged stable releases. If the tag was created after `--publish`, the first site
deployment omitted the new version. Run `zsh site/deploy.sh` again from the tagged checkout after pushing
the tag. Verify the new version appears first on [Release Notes](https://zigzagbrowser.com/release-notes/)
and run `python3 scripts/changelog-page.py --check` to check all languages.

Critical updates (`sparkle:criticalUpdate`, which skip the phases and push harder) are for security fixes only.

### Pausing or pulling a stable release

The stable feed is `updates/appcast.xml` on the site server. If a stable release turns out bad:

1. `ssh` to the server and go to the site's `updates` folder.
2. Keep a copy first: `cp appcast.xml appcast.xml.bak`.
3. Restore the previous known-good feed, or remove the bad release's `<item>…</item>` if older releases remain.
   Keep at least one valid release in the feed. An empty feed blocks the next publication. Macs that have already
   updated keep their installed version.
4. Do the same in `beta.xml` if the stable release was copied there.
5. Open an issue labeled `regression` and `severity: critical`, fix it in a patch, and release that.

To resume the same release, put the item back from `appcast.xml.bak`. The phases count from its `pubDate`, so groups
whose day has passed get it at once.

## Patch releases

A patch fixes what can't wait for the next minor: a crash, lost data, a security problem, or a core feature that broke.

A patch carries only fixes cherry-picked from `main`, nothing else.

- If `main` holds only fixes since the last stable, release from `main`.
- If `main` already has other work, start from the last stable tag (for example, `v1.1.0` for a 1.1.1 patch).
  Cherry-pick the fixes onto the release branch (`release/1.1` in this example) and keep them on `main` too.

A patch skips the week of betas, but still gets at least one beta and the pre-stable checklist.

## Bugs and labels

- `regression`: something that used to work. It blocks the stable release it was found in.
- `severity: critical`: crashes, data loss, security, or a core feature unusable. Fixed in a patch.
- `severity: high`: a feature broken for many people. Fixed in the next release.
- Everything else goes into a minor when it's ready.

Every fixed bug gets a test that fails without the fix, so it stays fixed.

### Regressions

Every regression gets:

- A GitHub issue labeled `regression`, in the milestone of the release that fixes it.
- A fix with a test that failed before it.
- A test for the whole class of setup we didn't cover, not only the one report. For a system proxy that was
  bypassed, that's a test for every way a proxy can be set, not only the one in the report.
- One line in the issue saying why it wasn't caught, such as "no test ran with a system proxy on". If the answer is
  a setup nobody tried, add it to the [pre-stable checklist](release-checklist.md).
