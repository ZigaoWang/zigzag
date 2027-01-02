# Contributing to Zigzag

Thanks for helping. Bug reports, fixes and ideas are all welcome. For anything bigger than a small fix, and for
any change to how something already works, please open an issue or comment on the existing one first, so we can
agree on the shape of it before you spend time on code.

Security problems don't go in issues or pull requests: see [SECURITY.md](SECURITY.md) for how to report them
privately.

Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Build and run

You need macOS 15.4 or later, Xcode 27 or later with the macOS 27 SDK, and XcodeGen.
For a local build without an Apple team, copy the example below and replace `yourname` in the bundle ID.
Git ignores `Config/Local.xcconfig`. Only Debug builds use it.

```sh
brew install xcodegen
cp -n Config/Local.example.xcconfig Config/Local.xcconfig
scripts/generate.sh
open Zigzag.xcodeproj
```

For a Personal Team, set `DEVELOPMENT_TEAM` to your team ID in the copy and remove
`CODE_SIGN_IDENTITY` and `CODE_SIGN_STYLE` to let Xcode sign automatically. Keep
`ZIGZAG_APP_ENTITLEMENTS = Config/LocalDebug.entitlements` for both setups. This leaves out iCloud
sync, push notifications and the shared password keychain group. You can also point this setting
at your own entitlements file, relative to the project root. The helper tools keep their own entitlements.

Run the **Zigzag** scheme. Debug builds are a separate app, "Zigzag Dev", with their own bundle ID, settings,
data and saved logins, so they never touch the Zigzag you use every day.

Change build settings in `project.yml`. Run `scripts/generate.sh` after cloning and whenever you change the spec
or add, remove or rename files. The script runs XcodeGen with a fixed hash seed to keep the embed phases in order.
Commit the resulting changes to `Zigzag.xcodeproj` with your work.

## Tests

```sh
TEST_RUNNER_ZIGZAG_TEST_VAULT=memory xcodebuild test -project Zigzag.xcodeproj -scheme Zigzag
```

`scripts/test.sh` splits the full suite across eight workers by default and runs the pseudo-localized layout tests
in a separate process. Use `-j 2` to limit the regular workers to two or `--only Suite` to run one suite.

On every pull request and push to `main` or a release branch, [GitHub Actions](.github/workflows/test.yml)
builds Zigzag with Xcode 27.2, signs it ad hoc and runs the suites in `scripts/ci-suites.txt`. A failed test run
includes its logs. The translation checks below only warn on pull requests, since the maintainers fill in translations.
The [nightly workflow](.github/workflows/nightly.yml) splits the full suite across four runners. Maintainers also
run the full suite locally before landing changes.

```sh
scripts/test.sh
python3 scripts/check-strings.py
python3 scripts/check-strings.py --notes Unreleased
```

The tests run inside a Debug build of Zigzag. `ZIGZAG_TEST_VAULT=memory`, which xcodebuild passes on through its
`TEST_RUNNER_` prefix, gives that build a password vault held in memory for the run, so it never reads, writes or
asks for passwords in your keychain. It works the same when you launch a Debug build by hand.

By default, the test host stays in the background with transparent windows. Media tests can still play sound.
Use a separate Mac or a VM with audio forwarding off to keep them out of your audio session.
A Debug build launched with `ZIGZAG_STAY_BEHIND=1`
stays behind the same way (its windows still show, under the app you're in) until you click it.

Logic you add or change needs tests in `ZigzagTests`, especially importing, passwords, extensions and anything
that parses data from outside. Test fixtures must be made up: never commit real logins, browsing data or
profiles.

Two fixtures aren't in the repository, and `.gitignore` keeps them out: `ZigzagTests/Fixtures/custom-progress-bar.crx`,
a real Chrome Web Store package that a few `CRXPackageTests` use (see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)),
and `ZigzagTests/Fixtures/ublock-scriptlets.json`, uBlock Origin's scriptlets for one `AdFiltersTests` test. Without
them those tests are skipped and everything else runs. Don't commit them.

## Swift formatting

Run `scripts/check-swift-format.sh` from the repository root before pushing. CI runs the same check with
Xcode 27.2 before building. The first phase covers `ZigzagCLI`, `ZigzagImageDecoder`, `ZigzagPDFRenderer`,
`ZigzagWebApp` and Swift files in `scripts`. Keep the surrounding style in `Zigzag` and `ZigzagTests`.

To fix a reported file, run `xcrun swift-format format --in-place ZigzagCLI/main.swift` with its path.
Review the diff and rerun the check. We use four spaces and a 160-column limit. The empty `rules` map
keeps the layout checks and leaves changes to declarations and access control to code review.

To skip formatting commits in local blame output, run `git config blame.ignoreRevsFile .git-blame-ignore-revs`.

## Code style

- **Match the surrounding code.** Read the file you're changing and follow its naming, structure and comments.
  A code comment is one short, factual line, and only where the code doesn't say it already.
- **New Swift code.** Prefer Swift value types where they fit, such as `Codable` for a fixed file format.
  Keep conversions close to the AppKit or WebKit call that needs them. Leave unrelated cleanup for a separate change.
- **Concurrency.** Prefer structured concurrency for work that can run asynchronously. Keep blocking waits
  off the main actor and never hold a lock across `await`. Preserve callback order when AppKit or WebKit needs
  an immediate answer. Cover changes to cancellation or timing with Swift Testing.
- **Deployment target.** Check the target in `project.yml` before adding an availability check.
  Skip the check if every supported system has the API.
- **Zigzag's own drawn controls.** New UI uses the controls in `Zigzag/Design` (`Controls.swift`,
  `ConfirmSheet.swift` and friends) and the values in `Tokens.swift` for spacing, type, color and motion, not
  stock AppKit buttons, alerts or sheets.
- **Light and dark.** Every screen must look right in both. Use the dynamic colors in `Tokens.Color`.
- **US English** in code, comments and everything people read in the app ("color", "favorite").
- Keep debug-only code inside `#if DEBUG`, so it never ships in a release build.
- Privacy first: nothing a person browses, types or saves leaves their Mac unless they ask for it.

## Behavior

Most people come to Zigzag from Chrome or Arc, so their behavior is the default: a shortcut, a menu order or what
happens when a tab closes should work the way those users expect, unless an issue agreed otherwise.

[specs/](specs/) lists how Zigzag behaves today, one line per behavior, each naming the test that checks it.

- A change to existing behavior is stated plainly in the changelog line (what it did before, what it does now), and
  the matching line in `specs/` is updated in the same pull request.
- A bug fix that brings back behavior `specs/` already describes doesn't touch `specs/`.
- Don't remove an option, a look or a shortcut people may have chosen. If something has to change, keep the old way
  as a choice, and ask in the issue first.
- Settled, so please open an issue before reopening: Pin and Favorites keep their names (#354), and Zigzag has no
  built-in AI assistant, only the optional, off-by-default MCP server for AI apps (#99).

## Localization

Zigzag speaks English, Simplified Chinese, Traditional Chinese, Japanese, Korean, German, French, Italian, Spanish,
Brazilian Portuguese, Russian, Dutch, Polish, and Turkish. Every word people read goes through
`String(localized: "…", comment: "…")`, with a comment that says where it appears. After adding or changing
strings, build and bring `Zigzag/Resources/Localizable.xcstrings` in step:

```sh
xcodebuild -project Zigzag.xcodeproj -scheme Zigzag -derivedDataPath build/dev build
scripts/sync-strings.sh build/dev
```

Write new strings in English only, each with a comment that says where it shows. You don't need to translate:
Zigzag ships in 14 languages, and the maintainers fill in every language before a release (`scripts/check-strings.py`
lists what's missing, and `scripts/release.sh` won't build until it's complete). Until then a new string reads in
English. If you speak one of the languages and want to translate your own strings too, follow that language's
glossary in [docs/i18n/glossaries](docs/i18n/glossaries). `LocalizationTests` checks whatever translations are there for formatting, names
and plurals.

[docs/i18n/README.md](docs/i18n/README.md) has the whole workflow: one sentence per string, plurals, dates and
numbers, the pseudo-locale for finding cut-off text, adding a language, and the release gate.

A change to README.md is in English too. The maintainers bring its translations in
[docs/i18n/readme](docs/i18n/readme) in step. Every README starts with the same small language line.

[docs/releasing.md](docs/releasing.md) explains version numbers, what each kind of release needs, and the bug labels.

If something that used to work breaks, label its issue `regression`. A regression blocks the next stable release.
Its fix comes with a test that failed before the fix and a test for the kind of setup that wasn't covered, and the
issue gets one line saying why it wasn't caught. [docs/releasing.md](docs/releasing.md#regressions) has the details.

Add each release's section to [CHANGELOG.md](CHANGELOG.md) in English. The maintainers translate it into every
language in [docs/i18n/changelog](docs/i18n/changelog) before the release, and the release gate checks each has the
same points and issue links. [docs/i18n/README.md](docs/i18n/README.md) says where every translated file lives.

## Website videos

Host new promotional videos outside this repository and link to them from the site. Replacing a tracked video
keeps every previous version in Git history. For a smaller checkout, use
`git clone --filter=blob:none https://github.com/ZigaoWang/zigzag.git`.

## Commits and pull requests

- [Conventional Commits](https://www.conventionalcommits.org) without a scope: `feat: …`, `fix: …`, `docs: …`,
  `test: …`, `chore: …`. Subjects are short and plain, and say what changed for the person using Zigzag. `style:`
  is for code formatting only, never for how something looks.
- Add `(#N)` to the subject when the commit is for an issue, as in `fix: scripts check the page again once it has loaded (#26)`.
- **Small commits**, one logical change each.
- **Small, focused pull requests**: one feature or fix each, so it can be reviewed and tried in the app. A pull
  request that changes a lot at once, or moves code around while changing it, is hard to review and slow to land;
  split it up, and talk big changes through in an issue before you start.
- Don't add or change files under `.github/workflows`; the maintainers look after CI.
- Write `Fixes #N` in the pull request so the issue closes with it.
- Every change people will notice gets a line under `## [Unreleased]`, in `### New` or `### Fixed`, in
  [CHANGELOG.md](CHANGELOG.md), in English. End the line with the issue link, and separate several with ", ":
  `([#311](…), [#312](…))`.
- Make sure the app builds and the tests pass, and say in the pull request how you checked your change. For UI,
  add before and after screenshots in light and dark.
- Draft pull requests aren't reviewed for merge. Mark yours ready when it is.
- Before merging, a maintainer may push small fixes on top of your branch, such as wording, a missing Chinese string
  or a test, and say so when merging.

## License of contributions

Zigzag's code is licensed under the Apache License, Version 2.0; see [LICENSE](LICENSE). By contributing, you
agree that your contribution is licensed under the same terms, as described in section 5 of the license, and that
you have the right to contribute it. The Zigzag name, icon and logo stay outside the license; see
[TRADEMARKS.md](TRADEMARKS.md).
