# Sync everything

**Status: built for 1.0** ([#595](https://github.com/ZigaoWang/zigzag/issues/595)). Sync with iCloud learns to carry
open tabs and the extension list, and you choose what syncs. The rules below are the contract; specs/sync.md has
them as spec lines with their tests.

## What syncs

Settings › General › Sync with iCloud gets "What syncs" under the status line, one switch each, shown while sync is
on. The switches are this Mac's own and never sync themselves.

| Switch | Carries | Default |
| --- | --- | --- |
| Spaces and pinned tabs | spaces, profiles, pinned pages, folders, live folders, site rules | on |
| Favorites | each profile's favorites and their splits | on |
| Settings | the preferences sync carries, the search engine | on |
| Open tabs | each space's open tabs | off |
| Extensions | the list of extensions each profile has | off |

The three that exist today stay on, so nothing changes for anyone until they turn something on. Open tabs needs
Spaces and pinned tabs (a tab list belongs to a space) and is dimmed without it. Profiles travel while Spaces or
Favorites does.

- A kind turned off: nothing of it is sent or taken from here; iCloud keeps its copy, other Macs keep theirs.
- A kind turned on again: merged as a first sync is. Nothing is removed; what's in both takes iCloud's version, what's
  only here is added. Something removed on another Mac meanwhile is removed here too, not brought back.

## Open tabs

Each space has one record, `tabs.<space>`, of type `OpenTabs`, with every open tab of that space across this Mac's
everyday windows: its address, title, place, the tab it's nested under, its tab group, and the space's groups and
splits. Pinned pages and favorites aren't open tabs (they sync on their own). History, back and forward, form data
and scroll position stay. Private windows are never read. A tab without a web address (a new tab, a file on this
Mac, Zigzag's own pages) stays on this Mac.

Merging is a union, with closes as removals: two Macs that both had tabs open end up with both sets. A tab goes only
when a Mac closes it (it's in that Mac's Recently Closed), noted in the record with when. A tab simply missing on a
Mac (a session that didn't come back, Start fresh, a closed window, a Mac that never had it) is never taken as closed:
it comes back from iCloud. Each tab is last writer wins on its own, so a tab moved on one Mac and renamed on another
keeps both, and a tab edited after it was closed elsewhere comes back. A tab's date counts from when it changed;
one found at launch counts from when the session was last saved, so an old session can't beat a newer edit.

Laid out on another Mac:

- New tabs come in asleep, in the first everyday window, in their place; they load when you click them.
- A tab closed elsewhere closes here and goes to Recently Closed, so ⇧⌘T brings it back.
- A tab that moved elsewhere moves here: a tab not running here opens at the new address when clicked, one running
  in the background loads it.
- A tab on screen here, or playing sound, is never closed or moved from another Mac. It stays as it is until you
  leave it; what you do to it next wins.
- The order follows the Mac that moved last; tabs only on this Mac keep their place after the tab they follow.

How often: tab changes are read after 5 seconds of quiet, at most every 30 seconds, never on each keystroke. Titles
are read as the session saves them (at most every 30 seconds). Fetches are sync's usual ones (a push, waking, every
15 minutes).

## Extensions

One record, `extensions`, of type `Extensions`: for each profile's extension, its store ID (Chrome Web Store) or
Firefox ID, name, kind, whether it's on, the profile, and when that last changed. Extensions loaded from a folder or
bundled in an app stay on this Mac (their files are on this Mac). Each entry is last writer wins on its own.

- Installed here → listed. Turned on or off here → on or off on every Mac that has it.
- On another Mac, one it doesn't have → offered once, in a toast: "uBlock Origin from your other Macs isn't on this
  Mac." Get opens its store page, in a space of its profile, where the usual review sheet installs it. With more than
  one, the toast's Show lists them in one sheet, each with Get. Never installed silently. Not asked again on that Mac
  after the toast.
- Removing one, while it syncs, asks: Remove from This Mac (Return), or Remove from All Macs. This Mac only: it stays
  listed for the other Macs and isn't offered here again. All Macs: the entry is marked removed and every Mac that
  has it removes it, its data with it, as removing by hand does.
- Missing here never means removed: a Mac without it never takes it off the list.

## Schema

Records stay what they are: a JSON `payload`, a `modified` date and a `format` number, so only two record types
are new. Before release the owner deploys them to Production in the CloudKit console
(iCloud.wang.zigao.zigzag, zone `Library` in the private database):

| Record type | Field | Type |
| --- | --- | --- |
| `OpenTabs` | `payload` | Bytes |
| | `modified` | Date/Time |
| | `format` | Int(64) |
| `Extensions` | `payload` | Bytes |
| | `modified` | Date/Time |
| | `format` | Int(64) |

Record names: `tabs.<space UUID>` (one per space) and `extensions`. No indexes are needed: CKSyncEngine reads by
zone changes. Development builds create the types on first save; tests use the stand-in for iCloud and never a real
account. An older Zigzag reads both types as kinds it doesn't know and leaves them alone.

## Data safety, and what fails how

Both new kinds go through the same session as the rest: the same first-sync claim, the same backup before the first
sync, the same account check, conflict handling, retries and the 900 KB record limit.

| What happens | What Zigzag does |
| --- | --- |
| Two Macs turn on Open tabs at once | Union: each keeps its tabs and gets the other's; nothing closes. |
| A session comes back empty or old (crash, Time Machine) | Missing tabs aren't closes; they come back from iCloud. This is the open tabs' mass-removal hold: only a close you made goes out. |
| Clear closes 40 tabs on one Mac | They close on the others too, and each Mac's Recently Closed holds them (⇧⌘T, ⌘Z). |
| A close and an edit of one tab at once | The later wins; a tab used after the close comes back. |
| A tab you're looking at is closed elsewhere | It stays open here; closing it later is yours. |
| A tab pinned, made a favorite or put in Zigzag Mini | It leaves the open tabs: closed on the other Macs, never opened twice here. |
| A tab archived on one Mac | Stays open on the others; the Mac that archived it doesn't lay it out again unless it changes elsewhere. |
| A space removed | Its tabs record goes with it. |
| A space's tabs over the record limit | Not sent, never trimmed; Settings says some of what syncs is too big. |
| No window open (all closed, Zigzag Mini only) | Tabs aren't read or laid out until a window is up. |
| An extension missing on a Mac | Offered once, never installed, never taken off the list. |
| An extension removed with All Macs | Removed on each Mac that has it; only that choice removes anywhere. |
| An extension the store no longer has | The offer opens its page, which says so; nothing else changes. |
| A kind turned off and on | Merged as a first sync, nothing removed. |
| Sync turned off | Everything stays; iCloud keeps its copy. |
| An older Zigzag on another Mac | Leaves the new records alone; they keep syncing between newer Macs. |

## Where it lives

New files, so the work beside it rebases easily: `Zigzag/Sync/SyncChoices.swift` (the switches, and what a kind turned
off keeps), `SyncOpenTabs.swift` (records, merge, export and lay out), `SyncExtensions.swift` (the same for
extensions), `SyncTabsHost.swift` and `SyncExtensionsHost.swift` (reading and changing the live tabs and
extensions), and `ZigzagTests/SyncEverythingTests.swift` (two simulated Macs on the stand-in for iCloud). Hooks in
existing code are one or two lines each: the new record kinds in `SyncRecords`, the export, apply and resolve calls,
the host's read and write, the Settings rows, and the remove-extension sheet.
