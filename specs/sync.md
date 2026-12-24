# Sync with iCloud

## Turning it on and off
- A new Zigzag, or one updated → Settings › General › Sync with iCloud is off, with nothing under it, and nothing touches iCloud.
  Test: SyncTests.theStatusLineSaysWhatSyncIsDoing
- Turn on Sync with iCloud → a sheet says what syncs, what stays on this Mac, and that it merges; Continue turns it on, Cancel leaves it off.
  Test: SyncTests.turningSyncOnAsksFirstThenBacksUpAndMerges
- Continue → a Zigzag backup of this Mac's library, with every preference sync carries, is saved in Backups first, then the first sync merges this Mac with iCloud. Restoring it adds back whatever is missing; it doesn't undo renames or remove what the merge added.
  Test: SyncTests.aBackupIsSavedBeforeTheFirstSync
  Test: SyncTests.turningSyncOnAsksFirstThenBacksUpAndMerges
- The backup can't be saved (a full disk) → sync stays off and says so; nothing goes to iCloud.
  Test: SyncTests.withoutABackupSyncStaysOff
- Zigzag's unit tests → never reach a real iCloud account: the test host's own sync is never entitled, and tests sync through a stand-in for iCloud.
  Test: SyncTests.turningSyncOnAsksFirstThenBacksUpAndMerges
- A debug build's test copy (its own data folder, ZIGZAG_DATA_DIR) → sync is off, never carried over from the dev build with its account. The copy reaches iCloud only during a launch with --sync-with-icloud; launched without it, it can't use iCloud whatever its switch says, and the switch is kept as it is for the next launch that asks. Only then can its syncremove command remove the dev build's iCloud copy. Release builds have no test copies.
  Test: DevDefaultsTests.aTestCopyNeverSyncsWithICloudUnlessAsked
- Turn it off → everything stays on this Mac as it is, and iCloud keeps its copy.
  Test: SyncTests.turningSyncOffKeepsEverythingHereAndICloudsCopy
- Remove from iCloud…, then Remove → iCloud's copy is removed for every Mac and sync turns off; this Mac keeps everything. Another Mac syncing with it turns sync off too and keeps its own.
  Test: SyncTests.removeFromICloudRemovesItForEveryMacAndBothKeepTheirOwn
- iCloud is busy, out of reach or refuses to remove it → a toast says it couldn't be removed; sync, its status and Remove from iCloud… stay as they were.
  Test: SyncTests.aRemovalICloudRefusesLeavesSyncAsItWas

## What syncs
- Spaces → their name, color, glass, icon, order and profile.
  Test: SyncTests.editsToDifferentThingsBothArrive
- Profiles → their name, color and order, matched by name on a second Mac; never their sign-ins, history or other website data.
  Test: SyncTests.profilesAndTheirFavoritesSync
  Test: SyncTests.aSecondMacsProfileOfTheSameNameIsTheSameProfile
- A profile's icon, and its place after a drag → arrive on the other Macs; a profile from a Zigzag before icons reads with none.
  Test: SyncTests.aProfilesOrderAndIconSync
- Pinned pages and folders → title, address, emoji or symbol, order, nesting, whether a folder is open and whether a page you set shows as a tile or a row; a pinned split stays a split.
  Test: SyncTests.foldersNestingIconsAndFoldStateSync
  Test: SyncTests.aPinnedSplitStaysASplit
  Test: SyncTests.aPinsTileOrRowChoiceSyncs
- Favorites → each profile's, in their order.
  Test: SyncTests.profilesAndTheirFavoritesSync
- A live folder → its source, its count and its name, never the pages it fetched; each Mac fetches its own.
  Test: SyncTests.aLiveFolderSyncsItsSourceNotItsPages
- Settings → preferences about how Zigzag behaves, sites in spaces, and per-site choices like zaps, compatibility mode, zoom and dark pages; never ones about this Mac (window sizes, the download folder, the update channel, debug switches) or what lets other apps in.
  Test: SyncTests.onlyPreferencesTravelNeverWhatIsAboutThisMac
- A preference changed on another Mac → takes effect here at once, as the same change made here does, without a relaunch: compatibility mode tells extensions and the content blocker and redoes the site's zaps and style on its open pages, ad blocking and its sites re-apply to open tabs, dark pages and full screen choices reach open pages, the sidebar, address bar, page edges, favorites per row, space names and pinned tabs as tiles redraw, page zoom moves open pages at the old default, the screen edge sidebar starts or stops, windows share tabs or stop, shortcuts change in the menus, translation choices, site icons and developer tools update, and a profile's sites without extensions apply to its extensions. The rest are read each time they're used. One that arrives as it already is here does nothing.
  Test: SyncTests.aSyncedPreferenceTakesEffectAsAChangeHereDoes
- Site permissions (camera, microphone, location, notifications, pop-ups, downloads), scripts allowed on a site where they're off, password filling and clearing cookies on quit → stay on each Mac. A grant is made on the Mac it's for, as in Safari; password filling follows the password app each Mac has; clearing cookies on quit turned on elsewhere would sign you out here. Blocking scripts on a site does travel.
  Test: SyncTests.permissionsPasswordFillingAndCookieClearingStayOnEachMac
- A profile's proxy in Settings › Network → stays on each Mac and out of backups: a proxy is about this Mac's network. Its username and password are in this Mac's Keychain only.
  Test: SyncTests.aProfilesProxyStaysOnEachMac
- A profile's Secure DNS in Settings › Network → stays on each Mac and out of backups, as its proxy does.
  Test: SyncTests.aProfilesProxyStaysOnEachMac
- History, cookies and website data, passwords, downloads, picture icons and space pictures → stay on this Mac. Passwords sync through iCloud Keychain as before. Open tabs and extensions stay too, until they're turned on under What syncs.
  Test: SyncTests.onlyPreferencesTravelNeverWhatIsAboutThisMac
  Test: SyncEverythingTests.openTabsAndExtensionsOffSendNothingOfThem
- A picture set here as a site's icon → stays when another Mac changes or resets its site icons; only an icon that Mac set for the same site takes its place.
  Test: SyncTests.picturesSetAsSiteIconsStayWhenAnotherMacChangesItsIcons
  Test: SyncTests.aMacWithOnlyPicturesSendsNoSiteIcons

## Choosing what syncs
- Sync with iCloud on → under it, a switch for each of Spaces and pinned tabs, Favorites, Settings, Open tabs and Extensions; hidden while sync is off. The switches are this Mac's own and never sync.
  Test: SyncEverythingTests.whatSyncsShowsWhileSyncIsOn
  Test: SyncEverythingTests.newKindsStartOffAndTheOthersOn
- A new Zigzag, or one updated → Spaces and pinned tabs, Favorites and Settings on, as they always synced; Open tabs and Extensions off, so nothing changes until you turn them on.
  Test: SyncEverythingTests.newKindsStartOffAndTheOthersOn
  Test: SyncEverythingTests.openTabsAndExtensionsOffSendNothingOfThem
- A kind turned off → nothing of it is sent from this Mac or taken from iCloud; iCloud and the other Macs keep theirs, and the rest keeps syncing.
  Test: SyncEverythingTests.favoritesTurnedOffNeitherGoUpNorComeDown
  Test: SyncEverythingTests.settingsTurnedOffStayOnEachMac
- A kind turned on again → merged as a first sync is: nothing is removed, what's in both takes iCloud's version, what's only here is added; something another Mac removed meanwhile is removed here too.
  Test: SyncEverythingTests.favoritesTurnedOffNeitherGoUpNorComeDown
  Test: SyncEverythingTests.turningOpenTabsOnOnASecondMacAddsItsTabsAndClosesNothing
  Test: SyncEverythingTests.aFavoriteRemovedWhileTheyWereOffStaysRemoved
- Two kinds off, then turned on one after the other → each still matches what it did before they were off, even renamed on another Mac meanwhile.
  Test: SyncEverythingTests.turningOneKindOnKeepsTheMatchesOfAnother
- Open tabs belong to spaces → with Spaces and pinned tabs off, open tabs don't sync either and their switch is dimmed. Profiles travel while Spaces and pinned tabs or Favorites does.
  Test: SyncEverythingTests.spacesTurnedOffKeepThisMacsPinsAndItsTabs

## Open tabs
- Open tabs on → each space's open tabs in this Mac's everyday windows travel: address, title, a name you gave, order, nesting, tab group, and the space's groups and splits. History, back and forward, form data and scroll position stay; private windows are never read; a tab without a web address (a new tab, a file, Zigzag's own pages) stays on its Mac; pinned pages and favorites sync as before, not as open tabs.
  Test: SyncEverythingTests.openTabsArriveOnTheOtherMacInTheirOrder
  Test: SyncEverythingTests.nestingGroupsAndSplitsTravel
  Test: SyncEverythingTests.onlyWebPagesAreOpenTabsThatTravel
  Test: SyncTabsHostTests.nestingGroupsAndSplitsAreLaidOut
  Test: SyncTabsHostTests.aNewTabNestedUnderOneHereStaysUnderIt
- A tab an AI app opened (it keeps to the AI Apps profile) → stays on its Mac: never sent to iCloud, so it doesn't come back on another Mac or after quitting.
  Test: SyncTabsHostTests.aTabAnAIAppOpenedNeverSyncs
- Another Mac's tabs → come in asleep in the first everyday window, in their places, and load when clicked. A window kept to another profile leaves them to the next window that can show their space. Archive tabs after counts from when they arrive.
  Test: SyncEverythingTests.openTabsArriveOnTheOtherMacInTheirOrder
  Test: SyncTabsHostTests.tabsFromAnotherMacComeInAsleepInTheFirstWindowInTheirPlaces
  Test: SyncTabsHostTests.manyTabsAtOnceComeInOnceEachInTheirOrder
  Test: SyncTabsHostTests.tabsFromAnotherMacGoToAWindowThatCanShowTheirSpace
  Test: SyncTabsHostTests.tabsFromAnotherMacCountAsSeenWhenTheyArrive
- A page changing its own title (an unread count, a countdown) → not a change to send; its title goes with its next change, so it never outlasts a close made on another Mac.
  Test: SyncTabsHostTests.aPageChangingItsOwnTitleIsntAChangeToSend
- Tabs laid out from another Mac → not sent back as changes made here: what a window can't show as it is there (a loaded page's own title, a tab kept in another window, where a page goes on its own after it was moved) counts from the other Mac's change.
  Test: SyncTabsHostTests.aNameFromAnotherMacIsTakenAndNotSentBackAsAChangeHere
  Test: SyncTabsHostTests.twoWindowsReadBackLaidOutAsOfTheOtherMacsOrder
  Test: SyncTabsHostTests.aPageThatGoesOnAfterAnotherMacMovedItIsntSentBack
- A sleeping tab another Mac moved to another page → it has nothing of the last page: no picture of it, and on another site that site's icon, or the globe until it loads.
  Test: SyncTabsHostTests.aSleepingTabMovedFromAnotherMacDropsTheLastPagesPictureAndIcon
- Two Macs with different tabs in a space (both turned on, or both used offline) → both keep theirs and get the other's.
  Test: SyncEverythingTests.twoMacsWithDifferentTabsBothKeepTheirs
  Test: SyncEverythingTests.twoOpenTabsRecordsMeetAsAUnion
- The same page open in a space on both Macs before they first sync open tabs → one tab, not two; a second one opened after is a tab of its own.
  Test: SyncEverythingTests.theSamePageOpenOnBothMacsBeforeTheyMeetIsOneTab
- A tab closed on one Mac → closes on the others, into Recently Closed, so ⇧⌘T brings it back.
  Test: SyncEverythingTests.aTabClosedOnOneMacClosesOnTheOther
  Test: SyncTabsHostTests.aTabClosedElsewhereGoesToRecentlyClosed
- Many tabs closed one after another between two reads → every close goes to the other Macs, not only the ones Recently Closed still holds.
  Test: SyncTabsHostTests.everyCloseBetweenTwoReadsIsSentPastTheReopenLimit
- A tab pinned, made a favorite or moved into Zigzag Mini → it's no longer an open tab: closed on the other Macs as a close is, and never opened a second time here; back among the tabs, it's open again everywhere. Used later on another Mac, it stays open there.
  Test: SyncTabsHostTests.aTabThatLeavesTheListIsClosedElsewhereAndNeverMadeAgainHere
  Test: SyncEverythingTests.aTabStillPinnedHereAndUsedLaterElsewhereIsntClosedThereAgain
- A tab archived on one Mac (Archive tabs after) → stays open on the others, where it may be in use; on the Mac that archived it, it isn't laid out again unless it changes elsewhere later.
  Test: SyncTabsHostTests.aTabArchivedHereStaysOpenElsewhereAndIsntLaidOutHereAgain
- A tab missing on a Mac without being closed (a session that didn't come back, Start fresh, a closed window, a Mac that never had it) → never taken as closed; it comes back from iCloud once a window is up.
  Test: SyncEverythingTests.aTabMissingWithoutACloseComesBackFromICloud
  Test: SyncTabsHostTests.aClosedWindowsTabsArentClosesForTheOtherMacs
- Every window closed with Zigzag still running, then a new one → iCloud's open tabs are laid out on it, the closed window's and what came in meanwhile.
  Test: SyncTabsHostTests.aWindowAfterNoneHasICloudsTabsLaidOutAgain
- A tab group renamed or folded on another Mac → it's so here too, in whichever window its tabs are.
  Test: SyncTabsHostTests.aGroupInAnotherWindowIsRenamedAndFoldedThere
- Tabs from another Mac in several spaces at once → they come in together, each in its group, and the sidebar redraws once.
  Test: SyncTabsHostTests.tabsArrivingInSeveralSpacesRedrawTheWindowOnce
  Test: SyncTabsHostTests.aTabMovedToAnotherSpaceArrivesInItsGroup
- A tab on screen, playing sound, in a call, sharing your screen or in the mini player, closed or moved on another Mac → stays as it is here, and isn't sent back; what you do with it next wins.
  Test: SyncEverythingTests.aTabOnScreenIsntClosedFromAnotherMac
  Test: SyncTabsHostTests.aTabOnScreenOrPlayingIsNeverClosedOrMovedFromAnotherMac
  Test: SyncTabsHostTests.aTabInUseIsNeverClosedFromAnotherMac
  Test: SyncTabsHostTests.whatsOnScreenIsReadAsProtected
  Test: SyncEverythingTests.aTabOnScreenMovedToAnotherSpaceElsewhereIsntSentBack
  Test: SyncEverythingTests.aTabOnScreenMovedToAnotherSpaceElsewhereKeepsItsPlace
  Test: SyncEverythingTests.aTabOnScreenMovedThenClosedElsewhereIsntSentBack
  Test: SyncEverythingTests.aTabOnScreenThatLeftAndCameBackElsewhereStaysOpenThere
- Tabs nested under a tab on screen, moved with it on another Mac → they move here, and are nested under it again once it has followed. Changed here before that, they stay nested on the other Macs.
  Test: SyncEverythingTests.tabsMovedWithOneOnScreenElsewhereStayNestedUnderIt
  Test: SyncEverythingTests.aNestedTabChangedBeforeItsParentFollowsStaysNested
  Test: SyncEverythingTests.aNestedTabOnScreenAsItsParentFollowsIsNestedOnceYouLeaveIt
- A tab with text you typed and haven't sent, closed or moved on another Mac → stays as it is here, as a tab on screen does, so the text isn't lost.
  Test: SyncTabsHostTests.aTabWithTextTypedIsNeverClosedOrMovedFromAnotherMac
- The same tab changed on two Macs → the later change wins, tab by tab; one closed on one Mac and used later on another comes back on both. A tab that came back with the session counts from when the session was last saved; one reopened later (Reopen Last Session, a backup) counts from then. A Mac whose clock runs ahead counts from when iCloud saved its change, and dates its own by iCloud's clock; one whose clock runs behind dates what it does after the newest change it has seen.
  Test: SyncEverythingTests.theLaterChangeToATabWinsAndOneUsedAfterItsCloseComesBack
  Test: SyncEverythingTests.tabsAndExtensionsDatedAheadOfICloudCountFromWhenItSavedThem
  Test: SyncTabsHostTests.aTabCountsFromItsSessionOnlyWhenItCameBackWithIt
  Test: SyncTabsHostTests.tabsAreDatedByICloudsClock
  Test: SyncEverythingTests.tabsChangedOnAMacWhoseClockIsBehindComeAfterWhatItLastSaw
- A tab closed, open again since, then closed again on either Mac → closes on the others too, as the first time.
  Test: SyncEverythingTests.aTabThatCameBackAfterACloseClosesAgainFromEitherMac
- Tabs moved on one Mac → the same order on the others; a tab only on one Mac keeps its place after the tab it follows.
  Test: SyncEverythingTests.aMoveOnOneMacReordersTheOther
  Test: SyncTabsHostTests.aMoveElsewhereReordersTheWindow
  Test: SyncTabsHostTests.aSecondLayoutFromAnOlderReadNeitherDuplicatesNorClosesNewTabs
- Splits are part of a space's layout → they follow the Mac that changed the layout last; a split kept on a Mac for a tab on screen there isn't sent back, and doesn't undo one made or ended on another Mac.
  Test: SyncEverythingTests.aSplitStaysWhileTheOtherMacShowsOneOfItsTabs
  Test: SyncTabsHostTests.aSplitMadeHereChangesTheSpacesLayout
- A space made on another Mac → arrives with its open tabs in the same sync.
  Test: SyncEverythingTests.aNewSpaceComesWithItsTabsInOneSync
- A space removed → its open tabs' record goes with it.
  Test: SyncEverythingTests.aSpaceRemovedTakesItsTabsWithIt
  Test: SyncTabsHostTests.tabsOfASpaceThatIsntHereArentMade
- How often → tab changes are read after 5 seconds of quiet, at most every 30, and go up with sync's usual sends; a space's tabs are one record.

## Extensions
- Extensions on → each profile's extensions from the Chrome Web Store or Firefox Add-ons are listed in iCloud with their name, whether they're on and their profile; never their settings or data. One loaded from a folder or bundled in an app stays on its Mac.
  Test: SyncEverythingTests.anExtensionMissingOnAMacIsOfferedNotInstalledAndNeverTakenOff
  Test: SyncEverythingTests.anOfferIsMadeOnceAndAStorePageIsWhereItInstalls
- One installed from a file (.crx or .xpi) → stays on its Mac like a folder's: not listed, never offered back there, and an entry the store's version left is kept as it was, so other Macs keep theirs; installed from the store again, it syncs again.
  Test: SyncEverythingTests.aFileInstallStaysOnItsMacAndTakesNothingOffTheOthers
  Test: CRXFileInstallTests.aFileInstallStaysOnThisMacForSync
- One another Mac has and this Mac doesn't → offered once in a toast, with Get, which opens its store page in a space of its profile to add it as usual; never installed without you. Not having it never takes it off the list.
  Test: SyncEverythingTests.anExtensionMissingOnAMacIsOfferedNotInstalledAndNeverTakenOff
  Test: SyncEverythingTests.anOfferIsMadeOnceAndAStorePageIsWhereItInstalls
- One that arrives while no everyday window is open → offered once a window comes forward; it counts as offered only once the toast has shown.
  Test: SyncEverythingTests.anOfferWithNoWindowToShowItWaitsForOne
- More than one → one toast, whose Show lists them, each with its icon (the puzzle piece without one) and Get, which opens that one's store page behind the list and then says Opened, still opening it again; never a tab for each at once.
  Test: SyncEverythingTests.manyOffersAreOneListEachWithGet
- Turned on or off on one Mac → the same on every Mac that has it. Its name as each Mac reads it (in its own language) isn't a change.
  Test: SyncEverythingTests.turningAnExtensionOffOnOneMacTurnsItOffOnTheOther
  Test: SyncEverythingTests.anExtensionNamedDifferentlyOnEachMacIsntSentBackAndForth
- Removing one → asks: Remove from This Mac (other Macs keep it, and it isn't offered here again) or Remove from All Macs (every Mac that has it removes it, with its data).
  Test: SyncEverythingTests.removedFromAllMacsRemovesItEverywhereAndFromThisMacOnlyKeepsItElsewhere

## The first sync
- A second Mac with its own library → put together with iCloud's, nothing removed: a space of the same name on the same profile, a folder of the same name in the same place and a pinned page with the same address in the same place are one, as iCloud has them, and what's only on this Mac is added beside where it was.
  Test: SyncTests.theFirstSyncMergesDuplicatesByNameAndAddress
- This Mac's pinned splits and favorites side by side, in a space or profile iCloud also has → still side by side, and on the other Macs too, unless iCloud has one of the pages beside another. Also when a kind is turned on again.
  Test: SyncTests.turningSyncOnKeepsPagesSideBySide
  Test: SyncTests.aSecondMacsFirstSpaceIsMatchedByNameNotCopied
- Something this Mac and iCloud both have under the same ID → matched by that ID before anything is matched by name or address, so another item's match never takes its record; the merge comes out the same whatever order it reads them in.
  Test: SyncTests.aFolderWithTheSameIDKeepsItsRecordWhateverTheOrder
  Test: SyncTests.theFirstMergeMatchesTheWalkedOne
- Two pinned pages or favorites whose addresses differ only after the # (a web app's views) → stay two.
  Test: SyncTests.pinsThatDifferOnlyAfterTheHashStayTwo
- The first Mac to turn sync on, finding iCloud empty → claims it with one record, saved only if no other Mac's claim is there, sends its library, then marks the claim complete. The claim stays until iCloud's copy is removed or reset.
- Sync turned on on two Macs at the same moment, both finding iCloud empty → only one claim is saved; the other Mac shows Syncing…, reads again on its usual schedule until the claim is complete, then merges as any Mac joining a library does. No copies are made, and nothing of either Mac's is removed.
  Test: SyncTests.twoMacsTurningSyncOnAtOnceMakeNoCopies
  Test: SyncTests.twoFirstSyncsAtOnceAgreeHoweverLateOneReads
  Test: SyncTests.aSecondMacWaitsForTheFirstMacsClaimToBeComplete
- The first Mac renews its claim before each part of its library goes up. One that stalls (asleep, offline, quit) and doesn't renew it for 30 minutes, counted from the later of iCloud's last save of the claim and when the waiting Mac first saw it (so a clock set wrong can't cut it short), has its claim taken over by a waiting Mac, which then sends as the first; of two waiting, only one takes it. When the stalled Mac comes back, its next renewal is refused: what it hadn't sent isn't sent, and it merges with what's there as a Mac joining does. What it sent before stalling stays, so only what it sent in its last part before stalling, and that the other Mac also has, can be there twice. Nothing is lost. An old claim left incomplete (a Mac that claimed and was turned off) is taken over the same way. A first Mac turned off and on, or quit just after its claim was saved, carries on and marks its claim complete.
  Test: SyncTests.aFirstMacQuittingHalfwayLosesNothing
  Test: SyncTests.aStalledFirstMacsClaimIsTakenOverWithoutCopies
  Test: SyncTests.anOldIncompleteClaimStillKeepsTwoAtOnceApart
  Test: SyncTests.aFirstMacTurnedOffAndOnHalfwayCompletesItsClaim
  Test: SyncTests.aClaimSavedJustBeforeAQuitIsCarriedOn
  Test: SyncTests.aFirstMacThatLostItsStateConverges
  Test: SyncTests.threeMacsAtOnceMakeNoCopies
  Test: SyncTests.aWaitingMacWhoseClockRunsAheadStillWaits
- A Mac joining later, when the claim is complete → merges at once, by name and full address, and keeps its own duplicate pins; what was moved or removed since the first sync isn't matched where it was.
  Test: SyncTests.aSecondMacJoiningNormallyKeepsItsOwnDuplicatePins
  Test: SyncTests.aLaterJoinerAfterARemovalMergesAtOnce
  Test: SyncTests.aLaterJoinerKeepsItsOwnDuplicatePin
  Test: SyncTests.aLaterJoinerWithoutARemovalKeepsItsDuplicatePin
  Test: SyncTests.aPinMovedSinceTheFirstSyncIsntMatchedWhereItWas
- Something iCloud doesn't have → added to iCloud, never removed from this Mac.
  Test: SyncTests.theFirstSyncNeverRemovesWhatIsOnlyHere
- A page only on this Mac, in a folder iCloud has in another space → it stays in the folder, in that space, and is added to iCloud. Also when Spaces and pinned tabs is turned on again.
  Test: SyncTests.aPageOnlyHereStaysInItsFolderAtAFirstSync
  Test: SyncTests.aPageOnlyHereStaysInAFolderThatWaitsAtAFirstSync
  Test: SyncEverythingTests.aPageOnlyHereStaysInItsFolderWhenSpacesAreTurnedOnAgain
- iCloud's copy reset, or sync turned on again after it was removed from iCloud → merged again, and nothing is added twice. A Mac that was offline during a reset matches its items as before the reset, even renamed ones, and nothing is copied; but as in any first sync, iCloud's version of what matched wins, so what that Mac changed offline is lost, and what it removed offline comes back from the Mac that sent first.
  Test: SyncTests.aResetWhileAnotherMacWasOfflineAddsNoCopies
  Test: SyncTests.turningSyncOnAgainAddsNothingTwice
- Sync turned off, things changed, and turned on again → what changed only on this Mac is kept, what changed only in iCloud is taken, and what changed on both goes to the later edit, this Mac's counting from when its library was last saved. What was removed here is removed everywhere, many at once held as at launch; what was removed in iCloud is removed here. Nothing is added twice. Turned on in another account, or after iCloud's copy was removed, it merges afresh as a first sync.
  Test: SyncTests.turningSyncOffRenamingAndOnAgainAddsNoCopy
  Test: SyncTests.turningSyncOnAgainKeepsWhatChangedOnEachSideWhileOff
  Test: SyncTests.turningSyncOnAgainAfterRemoveFromICloudMergesAfresh
- Something this Mac sends while it reads all of iCloud again (sync turned on again, a pin made meanwhile) → stays here and in iCloud the whole time; what the read's earlier pages didn't list isn't taken as removed when it's this Mac's own save made after the read began.
  Test: SyncTests.aPinSentDuringTheFullReadAfterTurningOnIsntTakenAsRemoved
- This Mac's library couldn't be read and Zigzag started afresh → merged again as on a first sync, so iCloud fills it in; nothing is removed from iCloud.
  Test: SyncTests.aLibraryThatCouldntBeReadIsFilledFromICloudNotEmptiedInto
- Zigzag quit before the first sync finished → the next start reads all of iCloud again before merging.
  Test: SyncTests.aFirstSyncCutShortReadsICloudAgainFromTheStart

## Two Macs at once
- Edits to different things on two Macs → both arrive on both.
  Test: SyncTests.editsToDifferentThingsBothArrive
- The same thing edited on two Macs → the later edit wins on both.
  Test: SyncTests.theLastEditToOnePageWins
- Which edit is later → each is dated by the Mac that made it, and that date is never later than when iCloud saved it, so a Mac whose clock runs ahead can't date its edits into the future. A Mac whose clock ran more than a minute ahead of iCloud's at its last save dates its own edits by iCloud's clock, so its edit made offline doesn't beat a later one from another Mac either. How far ahead is measured from when the send started, so a slow answer or a Mac asleep before it heard back never reads as a fast clock; more than 30 days ahead is no guide, and a corrected time is never before iCloud's newest save known here. The same goes for each preference and each removal note.
  Test: SyncTests.aMacWhoseClockRunsAheadDoesntWinALaterEdit
  Test: SyncTests.aStallAfterASaveIsntTakenForAFastClock
- A page moved on one Mac while another pins a new one → both keep their places.
  Test: SyncTests.aMoveAndAnInsertAtOnceBothKeepTheirPlaces
- Preferences changed on two Macs → each keeps the later value of each preference.
  Test: SyncTests.preferencesMeetKeyByKey
- A site zoomed to a whole 200% or 300% → counts from when you zoomed it, like any other zoom, so it isn't sent again unchanged and doesn't undo a later zoom from another Mac.
  Test: SyncTests.aWholeZoomIsntSentAgainNorUndoesAnotherMacsZoom
- Site rules or pinned splits changed on two Macs at once → each Mac's changes are kept, rule by rule and split by split.
  Test: SyncTests.siteRulesAndSplitsEditedOnTwoMacsKeepBoth
- Many pages added at one spot → only the places around it change, never the whole list's, so other Macs' edits to the rest aren't overwritten.
  Test: SyncTests.aMoveChangesOnlyThePlaceOfWhatMoved
- Edits made offline → sent when the Mac is back online, merged with what changed meanwhile.
  Test: SyncTests.editsMadeOfflineArriveWhenBackOnline
- Something removed here while offline, or while sync was off, and still on iCloud → it stays removed and goes from the other Macs too. Edited on another Mac after it was removed here → the edit counts: it comes back, and the old removal isn't sent.
  Test: SyncTests.aPageRemovedWhileSyncWasOffStaysRemoved
  Test: SyncTests.aRemovalMadeOfflineMeetsAnEdit
- Something removed on one Mac → removed on the other.
  Test: SyncTests.removalsReachTheOtherMac
- A folder removed on one Mac while a page is filed into it on another → the page stays, at the top level of its space.
  Test: SyncTests.aPageAddedToAFolderRemovedElsewhereMovesToTheTopOfItsSpace
- A space removed on one Mac while a page is pinned in it on another → the page stays, in the first space.
  Test: SyncTests.aSpaceRemovedElsewhereKeepsAPageJustPinnedInIt
- A page filed into that folder or pinned in that space and sent before the other Mac's removal was read → the same: it stays, at the top of its space or in the first space, on both Macs, never hidden waiting for a folder or space that won't come.
  Test: SyncTests.aPinSentBeforeItsRemovedFolderOrSpaceIsReadStaysInSight
- A space or folder removed with its pages, and another Mac reading the space's or folder's removal before the pages' (sent in more than one batch) → the pages wait for their own removal, never shown in another space or sent from there.
  Test: SyncTests.aSpaceOrFolderRemovedWithItsPinsInTwoBatchesBringsNoneBack
- A page removed on one Mac while it's edited on another → the later of the two wins (the edit, when they're at the same time): an edited page comes back, but an edit made before the removal and sent only later (a Mac restored from a backup) doesn't bring it back. Each Mac notes in iCloud what it removed and when, for 30 days; a save that finds its record gone waits for those notes to be read before it decides. A note dated ahead of this Mac's clock is ignored.
  Test: SyncTests.aPageEditedHereComesBackWhenRemovedElsewhere
  Test: SyncTests.aMacRestoredFromABackupDoesntBringBackAPinRemovedSince
  Test: SyncTests.aRestoredMacSendingBeforeAnyFetchDoesntBringBackARemovedPin
  Test: SyncTests.aRemovalFromAMacWhoseClockRunsFastDoesntBeatALaterEdit
- A profile removed on one Mac → stays on the others with its spaces, favorites, settings, sign-ins and website data, and from then on it's that Mac's own and no longer syncs. Its spaces keep syncing.
  Test: SyncTests.aProfileRemovedOnAnotherMacStaysHereWithItsSpaces
  Test: SyncTests.aProfilesFavoritesRemovedBeforeItStayWithItHere
  Test: SyncTests.aProfileRemovedElsewhereAndReadInPartsKeepsItsSpace
- A favorite removed on purpose from a profile that's removed later → stays removed; only what was removed with the profile, in the same fetch or the one just before, comes back with it.
  Test: SyncTests.aFavoriteRemovedOnPurposeDoesntComeBackWithItsProfileLater
- A preference too big for iCloud (long styles for many sites) → stays on this Mac and isn't replaced by another Mac's; the rest still sync.
  Test: SyncTests.aPreferenceTooBigForICloudStaysOnThisMac
- Preferences too big together for iCloud's one record (each under 200 KB, styles, dark pages and icons for thousands of sites) → the preferences' record isn't sent from this Mac; nothing is trimmed, sent as unset or removed because of it, and every Mac keeps its values. Pinned tabs, spaces, folders and favorites keep syncing, and other Macs' preference changes still arrive here, a smaller value included. Under Last synced, Settings says: Settings are too big to sync from this Mac. Pins and spaces still sync. Once they fit again, the next change goes up as usual, and what other Macs changed meanwhile isn't undone by older values from here.
  Test: SyncTests.settingsOverTheLimitArentSentAndPinsStillSync
  Test: SyncTests.twoMacsOverTheLimitTogetherLoseNothing
  Test: SyncTests.aSmallerValueFromAnotherMacIsTakenWhileOverTheLimit
- A pinned page too big for iCloud (a long data: address) → stays on this Mac and isn't sent, without asking iCloud again and again; under Last synced, Settings says how many of what stay on this Mac.
  Test: SyncTests.aRecordTooBigForICloudIsntSentAndStaysHere
- One of those in a Mac's first sync → the first sync is done once everything else is up, so a second Mac gets the rest at once.
  Test: SyncEverythingTests.aPageTooBigForICloudDoesntHoldUpTheFirstSync
- Thousands removed within 30 days, more removal notes than one record holds (or site rules bigger than a record) → that record isn't sent from this Mac, and Settings says some of what syncs is too big to send; the removals themselves, pins and spaces still sync.
  Test: SyncTests.aRemovalsRecordTooBigIsntSentAndRemovalsStillArrive
- Nothing changed → nothing is sent.
  Test: SyncTests.onceSettledNothingMoreIsSent
- A thousand pinned pages → sync without a wait, and one edit sends one record.
  Test: SyncTests.aThousandPinnedPagesSyncQuickly
- Sync's own state (Sync/State.json, megabytes with a big library) → encoded and written off the main thread, so typing and scrolling never wait for it: one write at a time, in the order asked, none lost; before quitting and when sync turns off it's on disk before Zigzag goes on.
  Test: SyncTests.theStateIsWrittenOffTheMainThreadInOrder
- A kind iCloud's schema doesn't have yet (open tabs or extensions before their record types are deployed to production: "Cannot create new type OpenTabs in production schema") → only that kind's records wait on this Mac; everything else keeps syncing and the status stays Last synced, never iCloud's error. Under Last synced, Settings says: Open tabs can't sync yet. The rest of sync is working. (Extensions, or both, the same way.) The switch stays on. That kind isn't sent again on every change: it's tried again on its own after 10 minutes, then a wait that doubles each time up to 6 hours, and goes up once iCloud takes it, when the line goes back to Last synced alone. The sync log notes it once, not each try. A first sync with such a kind still marks its claim complete, so other Macs can join.
  Test: SyncTests.aKindICloudDoesntHaveYetWaitsWhileTheRestSyncs
  Test: SyncTests.iCloudsMissingTypeErrorIsToldApart
  Test: SyncEverythingTests.aKindICloudDoesntHaveYetLeavesTheRestSyncing
- Records a newer Zigzag wrote → read, and their new fields and kinds are kept when this Mac edits or removes around them.
  Test: SyncTests.olderAndNewerRecordsStillRead
  Test: SyncTests.aNewerZigzagsFieldsSurviveAnEditHere
  Test: SyncTests.aKindOnlyANewerZigzagKnowsIsLeftAlone

## iCloud's state
- Under the switch, once synced → Last synced and when: just now, how long ago (5 minutes ago), or for more than a day the date and time, kept current while Settings is open, with Remove from iCloud…. Never before the first sync has completed.
  Test: SyncTests.theStatusLineSaysWhatSyncIsDoing
- Sync details, a disclosure beside the line while sync is on → what's in iCloud by kind (or Nothing in iCloud yet), Last synced with the date and time, how many changes wait to be sent (or Nothing waiting to send), how many iCloud refused, which go up again with the next sync (what's too big for iCloud is said on the line above it); with Sync Now, which fetches and sends at once.
  Test: SyncTests.syncDetailsSayWhatsInICloudWhatWaitsAndSyncNowFetches
- Help › Report a Problem → ends with sync's state and its log: the last 200 steps sync took (turned on, connected, fetched, saved, refused, held, tried again), each with its time and how many records of which kind, kept across relaunches in Sync. Never an address, a title, a record's ID or iCloud's own words, only error codes.
  Test: SyncTests.theSyncLogKeepsTwoHundredStepsByKindNeverAddresses
- The log's status lines → only changes that matter: Syncing… isn't noted, nor Synced again after Synced, so routine fetches and sends don't crowd out older steps.
  Test: SyncTests.theSyncLogLeavesOutRoutineSyncingAndSynced
- Last synced → the last time a fetch or send went through, even when nothing changed; kept across relaunches. One iCloud never answered doesn't count.
  Test: SyncTests.aFetchICloudNeverAnswersIsntASync
  Test: SyncTests.lastSyncedMovesAfterAnEmptyFetch
- Syncing… → only for the first sync, after turning sync on, or a fetch or send still going after 1.5 seconds. A quick catch-up (coming back to Zigzag, a wake, the timer, a retry, a push) leaves the line as it was.
  Test: SyncTests.aQuickCatchUpDoesntSaySyncing
  Test: SyncTests.aSlowCatchUpAndTheFirstSyncSaySyncing
- A defaults change sync doesn't carry (a window's frame) → nothing is sent and the line doesn't change.
  Test: SyncTests.anUnrelatedDefaultsChangeSendsNothing
- Offline and trying again, not signed in, another account, iCloud full, removals held or a failure → shown instead of Last synced.
  Test: SyncTests.errorsWinOverLastSynced
- Not signed in to iCloud → says so, with Open System Settings; nothing on this Mac changes.
  Test: SyncTests.theStatusLineSaysWhatSyncIsDoing
- Signed in to a different iCloud account → sync stops and says so; this Mac's library is never sent to that account until sync is turned off and on again, even when its sync state couldn't be read.
  Test: SyncTests.anotherAccountIsNeverSyncedWithoutAsking
  Test: SyncTests.aStateFileThatCouldntBeReadStillKnowsTheAccount
- iCloud full, unreachable or unavailable → says so in plain words; changes wait on this Mac.
  Test: SyncTests.theStatusLineSaysWhatSyncIsDoing
- iCloud unreachable or refusing a request (an outage, a flaky network, an account not ready yet) → Zigzag tries again on its own after 30 seconds, then twice as long each time up to 30 minutes, never sooner than iCloud asks; at once when the network comes back, the account changes or the Mac wakes. It stops when sync is turned off.
  Test: SyncTests.aFirstSyncICloudRefusesIsTriedAgainUntilItGoesThrough
  Test: SyncTests.theWaitDoublesUpToHalfAnHourAndIsNeverSoonerThanICloudAsks
  Test: SyncTests.iCloudRefusingOrLosingARequestShowsItTriesAgain
  Test: SyncTests.theNetworkComingBackTriesAtOnceButNotInALoop
  Test: SyncTests.turningSyncOffStopsTryingAgain
  Test: SyncTests.turningSyncOffWhileItConnectsLeavesNothingBehind
- iCloud full → says so, until everything that waited has gone up; changes wait on this Mac and are sent again after the same waits as when iCloud can't be reached, never at once.
  Test: SyncTests.aFullICloudWaitsLongerEachTimeAndSaysSoUntilThereIsRoom
  Test: SyncTests.aFullICloudIsTriedAgainWithTheUsualWaits
  Test: SyncTests.aFullICloudInsideAPartialFailureSaysFull
- Not signed in, iCloud restricted, or a Zigzag iCloud can't take → says so and doesn't try again on its own until the account or the network changes, or the Mac wakes.
  Test: SyncTests.anErrorWaitingWontFixWaitsForTheAccountOrNetwork
- Zigzag opened on a Mac that was off while things changed elsewhere → it fetches them as it connects, then sends what's waiting here, without waiting to be brought forward.
  Test: SyncTests.aMacStartedAfterItsFirstSyncFetchesWhatChangedWhileItWasAway
  Test: SyncTests.aFirstConnectionMergesThenSends
- The first sync on an iCloud that has no Zigzag library yet → this Mac's library goes up and makes it. iCloud's library gone after a sync (removed on another Mac, or iCloud's data deleted in System Settings), found by a fetch or a save → sync turns off here and says so, without trying again or making it again; this Mac keeps everything.
  Test: SyncTests.aFirstSyncIntoAnICloudWithoutTheZoneMergesWithNothing
  Test: SyncTests.aZoneRemovedAfterTheFirstSyncIsRemovedElsewhereNotTriedAgain
  Test: SyncTests.aSaveFindingTheZoneGoneNeverMakesItAgain
- The library found gone by a save, a removal or a fetch's error, before iCloud's own note of why → deleted in System Settings, sync turns off at once; otherwise Zigzag reads the database's changes first: iCloud's copy reset (its keys) merges again as a first sync, as when a fetch finds the reset, and a removal, or no note at all, turns sync off. Nothing on this Mac changes meanwhile, and the zone isn't made again until that's known. Reading the database's changes failing (offline) is no answer: sync stays on with its state, says it can't reach iCloud and asks again with the usual waits. While it asks, a deletion those changes bring is its answer, not acted on twice.
  Test: SyncTests.aResetASaveFindsFirstIsMergedAgainNotTurnedOff
  Test: SyncTests.aFailedCheckOfWhyTheZoneIsGoneLeavesSyncOn
  Test: SyncTests.whyTheZoneIsGoneIsTheDeletionTheDatabaseBrings
- Something changed on another Mac while Zigzag is open here → iCloud's push fetches it within seconds; pushes for other apps are ignored.
  Test: SyncTests.onlyZigzagsOwnPushesFromICloudFetch
- Zigzag quits in the middle of a fetch → what the fetch brought is saved with how far it read, and arrives at the next launch; nothing is skipped.
  Test: SyncTests.whatAFetchBroughtBeforeAQuitArrivesAfterIt
- No push arrives (CloudKit's scheduler refused it, or the Mac was off) → Zigzag reads the zone's changes itself, from where it last read, at launch, on waking, when brought forward after a minute away and every 15 minutes. A record read twice, or an older copy read late, changes nothing.
  Test: SyncTests.aMacStartedAfterItsFirstSyncFetchesWhatChangedWhileItWasAway
  Test: SyncTests.aRecordFetchedTwiceOrLateChangesNothing
- Edits made before sync connects (offline at launch, signed out for a while) or not yet sent when Zigzag quit → sent once it connects, from what this Mac knows is unsent, never only from the server's own queue.
  Test: SyncTests.editsMadeBeforeConnectingAreSentOnceConnected
- A page, folder or favorite read before its space, folder or profile (a send read halfway) → waits on this Mac until its parent arrives, and nothing is moved or sent back meanwhile. Each Mac sends spaces before folders before pages.
  Test: SyncTests.aPageArrivingBeforeItsSpaceWaitsForIt
- A folder moved to another space, read before its pages → the pages wait until they've moved too; nothing is left behind or sent back.
  Test: SyncTests.aFolderMovedToAnotherSpaceAndReadInPartsKeepsItsPages
  Test: SyncTests.aFolderMovedToAnotherSpaceAndReadAfterItsPagesKeepsThem
- The rest of a folder's move doesn't come within a minute (the other Mac went to sleep halfway) → its pages follow the folder here. While more of it keeps coming, or the zone can't be read, they wait.
  Test: SyncTests.aFoldersMoveStillArrivingIsntPutRightHalfway
- A page pinned in a folder, or a folder put in it, while another Mac moves that folder to another space → a minute or so after the move is read, it's in the folder, in its new space, on every Mac. The page's own later move still wins. A page an earlier Zigzag left hidden this way comes back the same way.
  Test: SyncTests.aPagePinnedInAFolderWhileAnotherMacMovesItGoesWithIt
  Test: SyncTests.aFolderChangedWhileItsPageWaitsWithItKeepsThePage
  Test: SyncTests.aPageLeftHiddenByItsFoldersMoveComesBackInIt
  Test: SyncTests.aPagesOwnMoveWinsOverFollowingItsFolder
  Test: SyncTests.aMacWithSpacesOffLeavesAPageItsFolderLeftBehind
- Pages side by side in such a folder → still side by side where the folder is, whichever Mac moved, folded or renamed it.
  Test: SyncTests.aSplitPinnedInAFolderWhileAnotherMacMovesItStaysASplit
  Test: SyncTests.aSplitInAFolderFoldedAfterAnotherMacMovedItStaysASplit
- A picture icon chosen on this Mac for a pinned page or folder → still there after it waited for its folder or space, also when Zigzag quit meanwhile.
  Test: SyncTests.aPictureIconStaysOnAPageAndAFolderThatWaited
- A page waits for its folder, and that folder is moved back or removed on this Mac → the page shows in the folder, or at the top of its space. It isn't taken for removed.
  Test: SyncTests.aPageWaitingForAFolderThatIsMovedBackOrRemovedStays
  Test: SyncTests.aPageThatShowsOnlyAsZigzagQuitsIsSavedInTheLibrary
- A folder folded or renamed later than another Mac moved it to another space → the later change wins, as for any item, and what's in the folder stays in it.
  Test: SyncTests.aFolderFoldedAfterAnotherMacMovedItKeepsItsPages
- A folder inside another is folded or renamed on one Mac after another Mac moved the outer one to another space → it stays in the outer one, in the new space, with its pages.
  Test: SyncTests.aFolderInsideAMovedOneFoldedLaterKeepsItsPages
- Folders inside folders that say different spaces → all are in the outermost one's.
  Test: SyncTests.aFoldersSpaceIsItsOutermostFoldersAndALoopHasOne
- A split (or favorites side by side) read before its pages → the split shows once they arrive, and isn't sent back without them meanwhile.
  Test: SyncTests.aSplitReadBeforeItsPagesIsKept
- Something inside a space, folder or profile only a newer Zigzag can read → left as it is, never moved or rewritten here.
  Test: SyncTests.whatsInsideARecordANewerZigzagWroteIsLeftAlone
- A preference only a newer Zigzag knows, or one of a profile this Mac doesn't have → kept in iCloud as it is, never sent back as unset.
  Test: SyncTests.preferencesThisVersionDoesntKnowAreKeptAsTheyAre
- Zigzag opened, or sync turned on, with many things gone from the library at once (an old Library.json put back from Time Machine, say: more than 10 of one kind, and more than a quarter of them) → those removals aren't sent; everything else takes iCloud's version, so the old copy's stale titles and pins aren't sent either. A toast and Settings say so, with Restore, which brings them back from iCloud, and Remove Everywhere, which removes them from iCloud and the other Macs. Everything else keeps syncing meanwhile, each edit with its own time.
  Test: SyncTests.aLibraryPutBackFromAnOldCopyIsntSentAsRemovals
  Test: SyncTests.manyRemovalsSentWhenAsked
  Test: SyncTests.restoringAnOldCopyTakesICloudsVersionOfEverythingElse
  Test: SyncTests.anEditWhileRemovalsAreHeldKeepsItsOwnTime
- Removals held at launch, with something pinned just before → what's new here stays and is sent; a pin an old copy has that was removed since doesn't come back. Held when sync is turned on again, everything else changed while off is this Mac's own and is sent.
  Test: SyncTests.aHeldLaunchKeepsAPinPinnedJustBeforeQuit
- An unpin undone just before quitting, at a launch that holds removals → the pin stays and is sent, since the library was saved after its removal.
  Test: SyncTests.anUndoneUnpinSurvivesAHeldLaunch
  Test: SyncTests.turningOnAfterTidyingUpWhileOffKeepsNewPinsAndRenames
- Zigzag opened with a Library.json older than the one sync last read (put back from a copy) → iCloud's version of everything, and nothing is sent.
  Test: SyncTests.aLibraryOlderThanTheOneLastSyncedSendsNothing
  Test: SyncTests.aClockOnceAheadDoesntMakeLaterLaunchesRollbacks
- iCloud's version laid out over what's here at launch (an older Library.json, or removals held) → a Zigzag backup of the library as it was, with its preferences, is saved in Backups first, only when that changes something. The toast says the library was an older copy and Zigzag brought it up to date from iCloud, that the older copy is in Zigzag's Backups folder, with Show in Finder; without a backup it says only the first.
  Test: SyncTests.anOlderLibraryIsBackedUpBeforeICloudsVersionIsLaidOut
- Removing things by hand, however many (a space with all its pins) → sent at once; only a library found changed at launch or when sync is turned on is checked.
  Test: SyncTests.removingASpaceAndItsPinsByHandIsSentAtOnce
- Profiles.json gone while iCloud has this Mac's other profiles → read as a file that couldn't be read, and merged again as on a first sync; no profile is removed from iCloud.
  Test: SyncTests.aMissingProfilesFileIsUnreadableNotEveryProfileRemoved
- A removal iCloud refuses because the record is already gone → taken as done, never asked again; one refused for another reason is asked again with the next sync.
  Test: SyncTests.aRemovalOfWhatsAlreadyGoneIsntAskedAgain
- iCloud refuses a save as stale without sending its own version → Zigzag fetches it, merges, and sends again; the change isn't dropped.
  Test: SyncTests.aConflictWithoutTheServersVersionIsFetchedThenSentAgain
- Sync turned off while a fetch is on its way → what it brings changes nothing here.
  Test: SyncTests.aFetchStillOnItsWayWhenSyncIsTurnedOffChangesNothing
- Two fetches crossing, the older bringing a removal after the newer brought the record back → the removal is ignored. Zigzag runs one catch-up at a time.
  Test: SyncTests.aLateRemovalFromAFetchThatCrossedANewerOneIsIgnored
  Test: SyncTests.aRemovalAfterThisMacsOwnSaveIsntTakenForStale
- Zigzag quit right after an edit → the edit is read before quitting; one found at the next launch counts from when the library was last saved, never from the launch, so it doesn't beat a later edit on another Mac.
  Test: SyncTests.anEditFoundAtLaunchCountsFromWhenItWasMade
- Zigzag ended (a crash, a power cut) after sync saved its state but before Library.json was saved → at the next launch what had just arrived is laid out again from iCloud, never sent as removed. Library.json is saved before sync's state.
  Test: SyncTests.endingBeforeLibraryJsonIsSavedDoesntRemoveWhatJustArrived
- Removals held → Settings says how many of what, that they're hidden here and stay in iCloud until you choose, and what else sync is doing (offline, signed out, iCloud full). Remove Everywhere asks first, naming how many of what. Library.json laid out from iCloud at launch because it was older → a toast says so. After Restore or Remove Everywhere, the line says Last synced as soon as nothing is left to send.
  Test: SyncTests.aLibraryPutBackFromAnOldCopyIsntSentAsRemovals
  Test: SyncTests.aLibraryOlderThanTheOneLastSyncedSendsNothing
  Test: SyncTests.afterASendTheLineSaysLastSyncedWhateverIsHeld
- A preference changed while sync was off → counts from when it changed (noted while off), or from when sync was turned on, never from the library file's date, so a later change on another Mac wins and an earlier one doesn't.
  Test: SyncTests.aPreferenceChangedWhileOffCountsFromWhenItChanged
