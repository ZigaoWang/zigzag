# Pre-stable checklist

About 10 minutes, on the release candidate's Release build, before `scripts/release.sh --publish`. It covers
setups unlike the maintainer's, where most regressions have shown up. Run the build in the test VM or a fresh user
account, never in the maintainer's own account: a Release build opens the real profile.

Write the result of each step in the release's milestone or tracking issue: pass, or the issue it failed with. Any
failure is a `regression` and blocks stable.

1. **Oldest supported macOS.** In the test VM on macOS 15.4 (`MACOSX_DEPLOYMENT_TARGET` in `project.yml`), install
   the build, open it, browse three sites, open Settings.
   Pass: it opens without a warning, pages load, nothing crashes or draws wrong.

2. **Fresh user account.** In a new macOS user account that has never run Zigzag, open the build and go through
   the first run.
   Pass: onboarding finishes, a first tab loads, quitting and opening again keeps the tabs.

3. **System proxy.** Turn on a local proxy app (any one, such as Clash or Proxyman) and set it as the system proxy in
   System Settings › Network › Details › Proxies. Load a few sites.
   Pass: the proxy's log shows Zigzag's requests, and pages load through it. With the proxy app quit, pages fail to
   load instead of going around it.

4. **Extensions.** Install uBlock Origin (Firefox build and Chrome build, one at a time), 1Password, Bitwarden and
   Dark Reader.
   Pass: each one's toolbar popup opens; uBlock blocks ads on a news site; 1Password and Bitwarden fill a login form;
   Dark Reader darkens a light page.

5. **Languages.** Zigzag ships in every language `docs/i18n/README.md` lists. Set Zigzag's language (System Settings ›
   General › Language & Region › Applications) to German, whose text runs longest, then Japanese, Simplified Chinese
   and one more that changed most since the last stable, and open the menus, Settings and the command bar.
   `scripts/check-strings.py` and `PseudoLocalizedLayoutTests` cover the rest: both must pass.
   Pass: everything is in that language, with no English left and no text cut off.

6. **iCloud sync.** First compare record types with the last stable: `diff <(scripts/record-types.sh vX.Y.Z)
   <(scripts/record-types.sh)`. If any are new, deploy the CloudKit schema to Production. Then on two Macs (or the
   VM and a fresh account) signed in to the same iCloud account, turn on sync, add a pin and a space on one.
   Pass: they show up on the other within a minute, and no sync error appears in Settings.

7. **Updating.** In the VM, install the previous stable, add a few tabs, a space and a saved login, quit, then
   replace it with the new build.
   Pass: the new build opens with the tabs, the space and the login all there.

8. **Small Mac.** If an 8 GB Mac is available (a MacBook Air), open five tabs and swipe between spaces and back and
   forward on a page like reddit.com.
   Pass: swipes follow the fingers without a stall, and back and forward land on the right page.
