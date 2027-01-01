# Address bar above the page

## The choices
- Settings › Appearance › Address bar above the page is a switch: Off → back, forward, reload and the address stay in the sidebar, with no bar above the page; On → they're in a bar above the page.
  Test: TopBarTests.theThreeAddressBarChoicesPlaceTheBar
  Test: SettingsPageTests.theAddressBarTogglesMapTheThreePlaces
- With Address bar above the page on, Hide automatically is a switch: Off → the bar stays above the page (Always); On → the same bar, there when a page opens, goes away as you read down (Autohide).
  Test: TopBarTests.theThreeAddressBarChoicesPlaceTheBar
  Test: SettingsPageTests.theAddressBarTogglesMapTheThreePlaces
- The old Address bar above the page switch turned on → Always; the switch is still written, so an older Zigzag keeps the bar.
  Test: TopBarTests.theOldSwitchIsAlwaysAndStillWrittenForAnOlderZigzag
- Settings › Appearance › Top bar size › Compact → the bar is shorter, with its buttons, address and split strips centered on its line; the sidebar's top row and toggle, the page and Autohide's travel follow. The bar still fits the address at every Sidebar size, and Full keeps the usual height. The bookmarks row directly under either bar stays 26pt high.
  Test: TopBarTests.compactTopBarCentersItsControlsAndEveryRowFollows
- Autohide turned off with the bar away → it comes straight back.
  Test: TopBarTests.turningAutohideOffBringsTheBarBack
- ⌘L, whichever the choice → the address opens for editing where it shows, with the URL selected: in the bar, or in
  the sidebar; Off with the sidebar hidden or folded to its icons, in the strip of the split pane you're in, or else at the top of the page
  where the bar's address would be, a page's own tools in the bar (localhost) or not.
  Test: TopBarTests.commandLEditsTheAddressWhereItShows
  Test: AddressTests.popupsOpenWhereTheAddressIs
  Test: PaneStripsTests.openLocationWithNoOtherAddressEditsThePanesStrip
- Dragging the grip at the bottom edge of the bar above the page → the bar and its page, sidebar row, bookmarks row and split strips follow the pointer between Full and Compact. Only a bar with room between the two sizes, a bar that is on screen and not put away, and a grip the sidebar doesn't cover show it. The height stops at both ends, and nothing is saved until release.
  Test: TopBarTests.draggingTheGripFollowsThePointerWithoutSaving
  Test: TopBarTests.draggingInSplitViewResizesTheRowAndItsStrips
  Test: TopBarTests.theGripHidesWithTheBarAutohideAndTheFloatingSidebar
  Test: TopBarTests.theGripHidesWhenTheBarHasOneHeight
  Test: TopBarTests.topBarGripIsThereInEveryWindowShape
- Releasing the grip → the bar moves to the preset nearest the release point with the usual ease-out, or straight there with Reduce Motion, then saves it for every window. Closing the window during the snap saves the chosen size immediately. Double-clicking the grip resets it to Full. Grabbing it again while it moves starts a new drag at the displayed height.
  Test: TopBarTests.grabbingTheGripDuringASettleTakesOverAtTheShownHeight
  Test: TopBarTests.releasingTheGripSnapsAndSavesTheNearerPreset
  Test: TopBarTests.theGripSnapsAtTheReleasePointAfterAReversal
  Test: TopBarTests.doubleClickingTheGripResetsToFull
  Test: TopBarTests.aDragInOneWindowMovesEveryWindowsBar
  Test: TopBarTests.closingTheWindowFinishesTheTopBarSnap
  Test: TopBarTests.settlingFollowsTheCurveAndSkipsItWithReduceMotion
- As a slider to VoiceOver → the grip reads “Top bar size”, Full or Compact; incrementing picks Full and decrementing picks Compact, through the same path as Settings.
  Test: TopBarTests.theGripIsASliderBetweenTwoSizes
- In The Whole Screen the revealed bar’s grip still resizes the bar but does not offer the Bookmarks Bar, which
  cannot show in that mode.
  Test: TopBarTests.theWholeScreenDoesNotOfferTheBookmarksBarOnAPull
- Drag past Full with the Bookmarks Bar hidden → the grip offers “Show bookmarks bar”. Release there to show the row in every window, or drag back to cancel.
  Test: TopBarTests.pullingTheGripPastFullOffersAndShowsTheBookmarksBar

## Collapsing the bar
- Dragging the grip above Compact by a small threshold shows Hide; released there, the bar collapses completely
  and the address returns to the sidebar, while the choice in Address bar above the page stays as it was. Released
  above Compact before that threshold, it still snaps to the nearer of Compact and Full.
  The release point decides even if the pointer reversed after the last drag event.
  Test: TopBarTests.draggingAboveCompactCollapsesOnlyPastTheThreshold
  Test: TopBarTests.releasingTheGripBackAtCompactCancelsHideInBothWindows
- Pulling a collapsed bar down brings it back: past a small threshold it enters at Compact and grows toward Full,
  snapping to whichever preset is nearer on release; dragging back above that threshold after it appears leaves it
  at Compact and snaps there on release, except dragging back up to the original press point before releasing
  cancels the pull-out and leaves the bar collapsed in every window with its saved size and placement unchanged.
  Always comes back open. Autohide still hides and returns. Pulling past Full offers the hidden Bookmarks Bar
  without changing the placement or locking the top bar open.
  Test: TopBarTests.pullingACollapsedBarDownEntersAtCompactAndSnaps
  Test: TopBarTests.pullOutDraggingBackAboveThresholdSnapsToCompact
  Test: TopBarTests.pullingCollapsedBarBackToPressPointCancelsInEveryWindow
  Test: TopBarTests.pullOutRestoresAlwaysAndAutohideWithoutLocking
  Test: TopBarTests.overDraggingPastFullDoesNotLatchOrChangePlace
- Only a bar in use for the address (Always or Hide automatically) is offered the grip and pull-out; with Off
  there is no bar to collapse or pull out. In full screen the native title bar and menu bar rules apply instead
  of a collapsed state. While collapsed the page takes the bar's room, the sidebar keeps its state and holds the
  address, each split pane's strip returns to its page, and the window buttons follow the same rules as with no
  bar; pulling back out restores them.
  Test: TopBarTests.collapsingIsOfferedOnlyWithTheBarInUse
  Test: TopBarTests.collapsedBarKeepsPlacementAndLayoutLikeNoBar
  Test: TopBarTests.collapsedBarInSplitReturnsStripsAndPullingThemBack
  Test: TopBarTests.fullScreenLeavesNoCustomCollapsedState
- Collapsing is shared across the app's windows and is kept while the app runs; it is not saved or synced.
  Settings › Appearance › Address bar above the page still shows the chosen placement, clears the collapsed
  state when a choice is made (Always or Hide automatically brings the bar back; Off turns it off), and changing
  Top bar size does not bring a collapsed bar back.
  Test: TopBarTests.collapsingAndPullingOutInOneWindowMovesEveryWindow
  Test: TopBarTests.settingsAddressPlaceRestoresAndClearsTheCollapsedBar

## Peeking at a collapsed bar
- With a windowed bar above the page collapsed, a small centered peek sits about 5 pt below the top edge; the
  top band stays usable for native window resizing and titlebar behavior. Only the small centered grip is a hit
  target and shows the row-resize cursor, not a full-width hover strip over page content or scrollbars. The peek is
  an overlay: the page does not move until the grip is dragged, and moving away hides it.
  Test: TopBarTests.topBarPeekGeometryIsCenteredBelowTheTopEdge
  Test: TopBarTests.topBarPeekIsOnlySmallCenteredOverlay
  Test: TopBarTests.topBarPeekRetractsWhenThePointerLeaves
- The peek is offered only where the top bar is in use (Always or Hide automatically), never with Off, in full
  screen or in The Whole Screen, and in every window sharing the collapsed state. Grabbing it pulls the bar back out
  through the collapsed bar's Compact/Full pull-out, restoring the chosen placement and split strips; traffic lights
  stay reachable. Releasing at the press point cancels the pull even if the last drag went farther.
  Test: TopBarTests.topBarPeekIsOfferedOnlyForCollapsedInUseWindows
  Test: TopBarTests.topBarPeekIsShownInEveryCollapsedWindow
  Test: TopBarTests.topBarPeekPullsTheCollapsedBarBackOut
  Test: TopBarTests.topBarPeekInSplitViewPullsBackThePanesStrips
  Test: TopBarTests.topBarPeekStaysClearOfTrafficLights
- VoiceOver's press on the peek, or on its Show top bar button exposed while the visual peek waits for the pointer,
  restores the collapsed bar to its saved size and placement (Always or Autohide) as releasing a pull-out drag does,
  without latching Autohide open. View › Show Top Bar does the same without hovering and is available only while the
  bar is collapsed. Both actions keep the saved preset when Compact and Full are the same height.
  Test: TopBarTests.topBarPeekAccessibilityPressRestoresTheBar
  Test: TopBarTests.topBarPeekIsReachableWithoutHovering

## The collapse toast
- Collapsing the bar shows one brief toast in the window that collapsed, never at launch or in other windows: it
  says the bar is hidden and how to bring it back by dragging down from the top, with Undo as its only action.
  Dismissing or ignoring it leaves the bar collapsed, recoverable from the top edge, and leaves the stored
  placement unchanged. In the narrowest window with a longer translation, its words and Undo fit.
  Test: TopBarTests.collapsingShowsOneToastWithUndo
  Test: TopBarTests.dismissingTheToastLeavesCollapseAndStoredPlacement
  Test: PseudoLocalizedLayoutTests.topBarCollapseToastFits
- Undo brings the bar back in the placement it had before collapsing, with that placement's normal behaviour in
  every window. It leaves Address bar above the page, Settings' choice, the stored and synced address placement,
  and other windows' placement unchanged.
  Restoring from another window through View or VoiceOver dismisses the Undo offer.
  Test: TopBarTests.undoRestoresThePreviousPlacement
  Test: TopBarTests.restoringTheBarFromAnotherWindowDismissesUndo
- Keeping the bar hidden for good is Address bar above the page Off in Settings; the collapse toast never changes
  the placement for any window.
  Test: TopBarTests.settingsAddressPlaceRestoresAndClearsTheCollapsedBar

## What the address shows
- Settings › Appearance › Address shows › Site only, as it starts → the site alone wherever the address rests: in the
  sidebar, in the bar above the page and in the folded sidebar when widened.
  Test: AddressOptionsTests.theAddressShowsTheSiteUntilChanged
- Full address → the path after the site too, as `FullAddress` writes it: no "https://" or "www.", never a user name,
  the site in the text's own ink and the rest quieter.
  Test: AddressOptionsTests.theFullAddressKeepsTheSiteStrongAndTheRestQuiet
  Test: AddressOptionsTests.theBarAbovePageShowsTheFullAddress
- Full address, too long for its room → it loses its end. With no room for the site and a few letters more, the site
  shows alone, shortened as Site only shortens it.
  Test: AddressOptionsTests.aLongAddressLosesItsEndNeverItsSite
- A page changing its address in place → the full address follows.
  Test: AddressOptionsTests.theFullAddressFollowsAPageChangingItInPlace
- Either way: an international name shows as "xn--…"; the not-secure mark (plain http, or a certificate let through on
  the warning page) sits before the site; Zigzag's own pages, an extension's page and files show their name, and an
  empty tab the prompt, or the one word Search where the whole prompt would be cut, as in the folded sidebar when
  widened.
  Test: AddressOptionsTests.pagesWithNoSiteKeepTheirName
  Test: AddressOptionsTests.thePromptIsOneWordWhereItWouldBeCut
  Test: AddressTests.thePromptFitsTheSidebarInEveryLanguage
  Test: AddressOptionsTests.theNotSecureMarkStaysBeforeTheSite
- Click a link, or a page moves on by itself → the address stays that of the page you see until the next page arrives,
  also when you click another link before it does.
  Test: SecurityFixesTests.theAddressIsThePagesUntilAnotherArrives
  Test: SecurityFixesTests.theAddressWaitsForALoadDoneForThePage
  Test: SecurityFixesTests.aPageChangingItsAddressKeepsTheNextOneWaiting
- An article → the Reader button in the address. It stays when you follow a link to a section of the page, go back from
  it or reload, and comes and goes on a site that changes pages without loading them, Back and Forward too.
  Test: EverydayFlowsTests.readerIsOfferedOnSectionsAndRoutes
- Clicking the address, ⌘L and copying it → the whole address, as before, whatever it shows.
  No test yet.
- Pages in a split → their strips show the full address either way, as the only thing telling two pages of one site
  apart. Site only leaves them as they are; Full address gives them its inks, and a long one loses its end there too.
  Test: AddressOptionsTests.aSplitsStripTakesTheFullAddresssInks
- Zigzag Mini and pop-up windows → always the full address, whatever the choice.
  No test yet.

## Width
- Settings › Appearance › Address bar width, with the address above the page → Standard, as it starts, or Wide. With
  the address in the sidebar the setting isn't there: it's as wide as the sidebar.
  Test: AddressOptionsTests.theWidthIsOfferedOnlyWithTheAddressAboveThePage
- Address bar width and Top bar size in Settings open in a second window → both rows hide and return together when
  Address bar above the page or Hide automatically changes, there or elsewhere.
  Test: AddressOptionsTests.theWidthAndTopBarSizeRowsComeAndGoTogetherInASecondWindow
- Wide → the address takes the room between the buttons at the bar's two ends, 960 points at most, centered over the
  page while that leaves it clear of them.
  Test: AddressOptionsTests.wideTakesTheBarsRoomUpToItsLimit
- In a split, each page's strip follows it.
  Test: AddressOptionsTests.aSplitsStripFollowsTheWidth

## The star
- Settings › Appearance › Star in the address › Always, as it starts → the star shows on every page that can be pinned.
- On hover → it shows while the pointer is on the address, or the keyboard's focus on the star. A pinned page's star
  always shows.
  Test: AddressOptionsTests.theStarComesWithThePointerAndStaysForAPinnedPage
- A page not drawn yet, in a window darker or lighter than the Mac (a private window) → the address, the buttons beside
  it and the bookmarks bar read in the window's own light or dark, never dark on dark.
  Test: TopBarTests.anUndrawnPagesBarReadsInItsWindowsLook
- A private window on a Mac in light mode → its address field is as dark as the rest of the window, and so is a split's
  card in the tab overview.
  Test: TopBarTests.aPrivateWindowsAddressFieldIsDark
  Test: PaneStripsTests.aPrivateSplitsCardInTheOverviewIsDark
- A pinned page's star → filled, in the color of the space the page is in, as you switch or swipe between spaces and as
  that space's color changes.
  Test: SpaceSwitchLookTests.aPinnedPagesStarTakesItsSpacesColor
  Test: SpaceSwitchLookTests.theAddressFollowsItsSpacesNewColor
- On hover, out of sight → the site has the star's room, nothing else moves as it comes and goes, Tab and VoiceOver
  still reach it, and a click where it would be is the address's.
  Test: AddressOptionsTests.theHiddenStarKeepsItsPlaceForTheKeyboardAndTakesNoClicks
  Test: AddressOptionsTests.theOtherButtonsStayPutAsTheStarComes
- The same in the bar above the page, whose address keeps its width.
  Test: AddressOptionsTests.theBarsAddressKeepsItsWidthAsTheStarComes
- In the bar above the page, with the star there or not → the site is in the middle of its field while it's clear of
  the star; a longer address gives way to it.
  Test: AddressOptionsTests.theBarsAddressIsInItsMiddleBesideTheStar

## Typing an address
- A host and the start of its port (localhost:5) → it completes to the server you've used that goes on so (localhost:5173), whether it's pinned, a favorite, open or in History, on the scheme it was used with.
  Test: CommandBarSearchIndexTests.theStartOfAPortCompletes
- A host with its scheme's own port (localhost:80) → that site when you've been to it, not one whose port goes on from there (localhost:8080).
  Test: InlineCompletionTests.aSchemesOwnPortIsTheSiteItself
- A full http, https or file address with a space in it past its site (https://files.example.com/Shared Documents/Plan.pdf), typed, pasted or dropped on an address → it opens with the space as %20, with the web search for it in the next row. What's encoded in it already stays as it is.
  Test: AddressTests.aFullAddressMayHaveSpacesInIt
  Test: AddressDropTests.textThatReadsAsAnAddressLoads
- A site with words after it (https://example.com is down), several links on one line, or a link and words pasted or dropped from several lines, edited or not → searched, with suggestions as for any words.
  Test: AddressTests.aFullAddressMayHaveSpacesInIt
  Test: AddressDropTests.otherTextIsSearchedFor
  Test: LinkListTests.aLinkAndWordsFromSeveralLinesAreSearched
- Edit › Paste and Match Style in the command bar → what's pasted is taken as with Paste, a list of links too.
  Test: IMECommitTests.bothPastesAreTheFieldEditorsOwn
- A server's short name with a port, or with a slash right after it and nothing more (nas:5000, router/) → it opens over http, with the web search for it in the next row; pasted with Paste and Go or dropped on an address, it opens too. A word alone, and/or, 16:9 and 10:30 are searched.
  Test: AddressTests.aServersShortNameTakesAPortOrASlash
  Test: CommandBarFillTests.aServerYouHaveBeenToKeepsItsSearch
  Test: AddressDropTests.textThatReadsAsAnAddressLoads
- Either of these selected in a page's text → no Open for it in the right-click menu.
  Test: AddressTests.aFullAddressMayHaveSpacesInIt
  Test: AddressTests.aServersShortNameTakesAPortOrASlash

## Pasting a list of links
- Several links, one a line, pasted into ⌘T or ⌘L → the first row is Open 5 Links in Tabs, with the search the words
  would be under it. Return opens them all as tabs behind the page you're on, in the list's order, where new tabs go,
  in the space you're in.
  Test: LinkListTests.aPastedListOffersToOpenItsLinks
  Test: LinkListTests.theLinksOpenBehindInOrderWithoutLoading
- They don't load until you go to them. In a window with no page, the first one shows.
  Test: LinkListTests.theLinksOpenBehindInOrderWithoutLoading
  Test: LinkListTests.inAnEmptyWindowTheFirstLinkShows
- More than 10 → it asks first.
  Test: LinkListTests.moreThanTenAskFirst
- ⌘Z → closes them all again.
  Test: LinkListTests.oneUndoClosesThemAll
- A list is two or more http or https links and nothing else, blank lines aside. A line may have its title before the
  link, or be a Markdown link, with a bullet or number in front; the tab goes by that title until it loads.
  Test: LinkListTests.plainTitledAndMarkdownLines
- Any line that isn't a link, or a link that isn't http or https → the text is searched, as before.
  Test: LinkListTests.anythingElseIsNotAList
- Changing the pasted text → it's no longer a list, and is searched.
  Test: LinkListTests.editingThePastedTextTakesTheOfferAway
- Right-click in the field with a list copied → Paste and Open 5 Links, in Paste and Go's place.
  Test: LinkListTests.theFieldsMenuOpensACopiedList
- Zigzag Mini, New Split View, Search History and a site's or extension's own search each want one thing → no list there.
  Test: LinkListTests.aSplitTakesNoList

## New Split View's command bar
- ⌃⇧= → the bar opens in the middle of the empty pane, not of the window, as high in it as ⌘T's is over a page.
  Test: SplitCloseTests.newSplitViewsBarIsInTheMiddleOfItsPane
  Test: CommandBarPlacementTests.inAPaneItIsCenteredInIt
- In a narrow pane results show the title above the address, even when selected. A tab opens in Split View.
  The bar stays inside the pane unless resizing leaves too little room for the field and a result.
  Test: CommandBarArrivalTests.narrowSplitKeepsTheDestinationVisible
  Test: CommandBarPlacementTests.anUnevenSplitKeepsTheFieldUsableAfterResizing
  Test: SplitCloseTests.newSplitViewsBarIsInTheMiddleOfItsPane
  Test: CommandBarPlacementTests.aNarrowBarStaysInItsPane
- Drag it → it moves for this once; the next New Split View opens in its pane's middle, and ⌘T where it did.
  Test: SplitCloseTests.draggingNewSplitViewsBarKeepsNoPlace
- ⌘L with it open → the empty pane goes and the page's address is edited where it is.
  Test: SplitCloseTests.newSplitViewUnderTheAddressBar

## Camera and microphone
- A page using the camera or microphone → a button for each device in the address, orange and pressed; a click silences that device without ending the call and the button shows a slash, and another click turns it back on.
  Test: AddressCaptureTests.eachDeviceHasItsOwnButton
  Test: AddressCaptureTests.aMutedDeviceShowsASlashAndStaysInTheBar
- A device you muted, and the page asks for it again → it stays muted; only you turn it back on. A page started again after its tab slept starts unmuted.
  Test: LiveBlockTests.aMutedCameraStaysMutedWhenThePageAsksAgain
  Test: LiveBlockTests.aNewWebViewForgetsYourMute
- A device the page isn't using → no button for it; the field keeps room for one button per device actually in use.
  Test: AddressCaptureTests.oneDeviceTakesOneButtonsRoom
- Right-click a device's button, or hold a finger on it → Stop for that device, then Always Allow on This Site, or Ask Every Time once it's allowed; a private window offers Stop only.
  Test: CaptureMenuTests.stopAndTheSitesAnswer
- Always Allow there for a call embedded in the page → kept for the embedded site that is capturing, on that page.
  Test: CaptureMenuTests.alwaysAllowKeepsTheAnswerForTheFrameCapturing

## Autohide
- Scroll down → the bar moves up with the page from its first point and the page takes its room; once it's out, the page scrolls as usual.
  Test: TopBarTests.autohideIsBoundToThePagesPosition
- In a split with the Bookmarks Bar visible, the strips above the shared row stay in place. A lower pane's strip still hides as it scrolls. Hide bookmarks and each pane's strip can hide independently again.
  Test: TopBarTests.splitPagesStayBelowSharedBookmarks
  Test: TopBarTests.sharedBookmarksLeaveTheLowerPaneFreeToScroll
- While the bar moves, the content moves with your fingers once, not twice.
  Test: TopBarTests.thePagesOwnMovementMovesTheBar
  Test: TopBarTests.thePageScrollsBackByItsOwnMove
  Test: TopBarTests.openLocationKeepsACenteredPageStill
- At double zoom, an eight-pixel page scroll moves the bar sixteen points. The page gives back the same eight pixels.
  Test: TopBarTests.aZoomedPageAndItsBarShareOneScroll
- Stop scrolling with the bar part way out → it slides the rest of the way to whichever end is nearer; while your fingers are still on the trackpad it stays.
  Test: TopBarTests.aBarLeftPartWayOutSettles
  Test: TopBarTests.fingersThatOnlyRestHoldTheBar
  Test: TopBarTests.theFirstScrollReportKeepsTheTrackpadGesture
- While a page glides after you lift your fingers, the bar waits for momentum to stop before settling, even if the page is slow to report its scroll.
  Test: TopBarTests.momentumKeepsTheBarFromSettlingBetweenPageReports
- Scroll back up in the same swipe, wheel burst or scroll bar drag that took the bar fully out → it stays out; the next one brings it back as you scroll up.
  Test: TopBarTests.aGestureThatClosedTheBarDoesNotReopenIt
  Test: TopBarTests.aScrollBarDragThatClosedTheBarDoesNotReopenIt
- With the bar fully hidden, the first 24 points up in a fresh swipe or wheel burst scroll only the page. Further movement brings the bar back point for point. Reaching the top always reveals it.
  Test: TopBarTests.aShortReversalLeavesTheBarHidden
- Release the scroll bar with the address bar partly visible → it settles even if the page sends no further scroll.
  Test: TopBarTests.aScrollBarReleaseSettlesWithoutAnotherScroll
- Scroll with the arrow keys, Space, Page Up or Down after a swipe took it out → a new gesture: scrolling up brings the bar back.
  Test: TopBarTests.aKeyScrollAfterATrackpadCloseBringsTheBarBack
- Scroll up to the page's very top, or scroll up with the page already there → the bar is back.
  Test: TopBarTests.theVeryTopAlwaysBringsTheBarBack
  Test: TopBarTests.aScrollUpAtThePagesTopBringsTheBarBack
- It slides back in at the page's top → the page slides down with it, from where it was.
  Test: TopBarTests.thePageSlidesDownWithTheBarAtItsTop
  Test: TopBarTests.theBarSlidesInAtTheVeryTop
- Pull a page on its own past its top → the bar goes down with it and springs back with it.
  Test: TopBarTests.theBarBouncesWithThePage
- Scroll up with the pointer near the window's top → the bar follows and comes in under the pointer; stopped part way
  there, it slides all the way in.
  Test: TopBarTests.aPartShownBarUnderThePointerComesAllTheWayIn
  Test: TopBarTests.thePointerIsOnWhatShowsOfAPanesBar
- The page scrolls by itself (a chat, a feed) → the bar stays where it is.
  Test: TopBarTests.theVeryTopAlwaysBringsTheBarBack
- Type in a field on the page → the bar stays where it is, there or away.
  Test: TopBarTests.typingInAFieldHoldsTheBarWhereItIs
- Move the pointer to the window's top → the bar slides back. In full screen the screen's top is the menu bar's; when AppKit's title bar comes down with the traffic lights, an Autohide bar that was away returns with them, and goes away with them again unless the person brought it back.
  Test: TopBarTests.thePointerAtTheTopBringsTheBarBack
  Test: TopBarTests.fullScreenGivesTheScreenTopToTheMenuBar
  Test: TopBarTests.onlyActualScrollingKeepsTheBarAfterATemporaryReveal
  Test: TopBarTests.fullScreenTitlebarBringsAutohideBarWithIt
  Test: TopBarTests.userRevealedAutohideBarStaysAfterFullScreenTitlebarLeaves
- Leave the pointer at the top while the page is still scrolling → the bar stays visible, including on a framed page.
  Test: TopBarTests.theTopEdgeKeepsTheFramedBarThroughMomentum
- ⌘L → the bar is back with the address to edit, and stays while you do.
  Test: TopBarTests.openLocationBringsTheBarBack
  Test: TopBarTests.openLocationFromAnotherWindowBringsTheBarBack
- The bar slides on its own (settling, the pointer at the top, ⌘L) → the page scrolls by as much, so what's under the
  pointer stays there; only where the page can't scroll that far (at its very top) does it move.
  Test: TopBarTests.aBarMovingOnItsOwnKeepsThePageUnderThePointer
- Outside Split View, the Bookmarks Bar is on → its row slides fully out of the window and back with the address bar.
  Test: TopBarTests.theBookmarksBarSlidesWithTheBar
  Test: TopBarTests.theBookmarksRowLeavesTheWindowWithTheBar
  Test: TopBarTests.theBookmarksRowSlidesBackInWithTheBar
- Scroll while it slides on its own → the bar and the page move with your fingers together, neither runs ahead.
  Test: TopBarTests.aScrollThatCatchesASlidingBarKeepsItOnThePage
- At the page's end the bar goes and comes as anywhere else: the content doesn't jump by the bar's height.
  Test: TopBarTests.theContentStaysPutAtThePagesEnd
- The page moves under a still pointer as the bar goes or comes → its hover, the pointer's shape and the link address
  follow at once, without moving the pointer.
  Test: TopBarTests.aPageMovedUnderAStillPointerHearsWhereItIs
- A finger on a touch display where the bar was → it slides back, and that tap does nothing else.
  Test: TopBarTests.aFingerWhereTheBarWentBringsItBack
- Open a new page → the bar is there; a page changing its address in place doesn't bring it back.
  Test: TopBarTests.aNewDocumentResetsTheBarButANavigationChangeDoesNot
- In split view, a page that loads in the pane you aren't in → its bar is there, the others as they were.
  Test: TopBarTests.aNewDocumentInTheOtherPaneBringsItsBarBack
- Switch tabs → the bar is there.
  Test: TopBarTests.switchingTabsBringsTheBarBack
- A page takes The Whole Screen → Autohide stands down and the bar comes down from the top as The Whole Screen has it; leaving gives Autohide back with the bar there.
  Test: TopBarTests.theWholeScreenSuppressesAutohide
  Test: TopBarTests.leavingTheWholeScreenRestoresAutohide
- In split view → each page's bar or strip goes with that page's own scroll, the others stay.
  Test: TopBarTests.aSplitScrollHidesOnlyItsOwnBar
  Test: TopBarTests.splitAutohideMovesOnlyItsOwnPane
- Swap panes while the full-screen title bar is down → when it slides away, neither page inherits the other page’s hidden bar.
  Test: TopBarTests.swappingPanesDuringATitlebarRevealDoesNotHideTheOtherPagesBar

## Native toolbar
- Browser windows are backed by an empty native toolbar without changing the drawn bar's geometry, appearance or page inset; Mini and WebApp windows stay toolbar-free.
  Test: NativeToolbarTests.windowsUseAVisibleEmptyNativeToolbar
  Test: NativeToolbarTests.nativeToolbarKeepsTheTopBarsGeometryAndFrame
  Test: NativeToolbarTests.nativeToolbarDrawsNoChromeInTheBarBand
  Test: NativeToolbarTests.miniWindowsStayToolbarFree
  Test: NativeToolbarTests.installedAppWindowsStayToolbarFree
- Full-screen phases hide the native toolbar and restore it on exit without changing the drawn full-screen bar; the full-screen titlebar backdrop and traffic lights keep their behavior.
  Test: NativeToolbarTests.fullScreenHidesTheWindowsToolbarUntilWindowed
  Test: NativeToolbarTests.nativeToolbarKeepsTheCustomTrafficLightPlacement
  Test: NativeToolbarTests.attachedNativeToolbarKeepsTheFullScreenTitlebarBackdropAndLights
- All top-bar and titlebar-band controls are reached by one generic route, with existing empty-chrome, touch, ResizeHandle, menu, drag, hover/tooltip and floating-panel guards preserved; traffic lights and AppKit toolbar controls remain native, and empty-bar drag and double-click still work.
  Test: TitlebarBandTests.oneResolverReachesEveryControlInTheTopBarBand
  Test: TitlebarBandTests.rightClickAndControlClickOpenTheControlsMenus
  Test: TitlebarBandTests.middleClickAndDragsFollowThePressedControl
  Test: TitlebarBandTests.dragAndReleaseOutsideTheBandStillEndsAtThePressTarget
  Test: TitlebarBandTests.emptyBarSpaceStillDragsAndDoubleClickZooms
  Test: TitlebarBandTests.trafficLightsAndAppKitControlsAreLeftNative
  Test: TitlebarBandTests.hiddenControlsAreNotForcedUnderTheBand
  Test: TitlebarBandTests.pageUnderTheBarBandAndPageOutsideItKeepTheirPresses
  Test: TitlebarBandTests.hoverAndTooltipsStayOnTheControlUnderTheBand
  Test: TitlebarBandTests.panelBareSurfaceInTheTitlebarBandStaysWithThePanel
  Test: TitlebarBandTests.emptyChromeKeepsNoDebugTargetAndIsEmptyTitlebar
  Test: TitlebarBandTests.touchTapAndResizeHandleDoubleClickKeepTheirGuards
- With Hide automatically, pointer moves into the revealed bar keep it revealed and its controls usable; a new scroll-down hides it again, split panes keep their own bars, and full-screen titlebar reveal shows and hides the autohide bar without exposing the native toolbar.
  Test: NativeToolbarTests.hideAutomaticallyRevealTakesPointerMovesIntoTheRevealedBar
  Test: NativeToolbarTests.hideAutomaticallyRevealedControlsAcceptClicksMenusAndDrags
  Test: NativeToolbarTests.hideAutomaticallyRevealsAgainAfterANewScrollDownAndScrollUp
  Test: NativeToolbarTests.hideAutomaticallyRevealWorksInSplitPanes
  Test: NativeToolbarTests.fullScreenTitlebarRevealKeepsTheNativeToolbarOutOfTheWay
  Test: NativeToolbarTests.attachedNativeToolbarKeepsFullScreenTitlebarRevealAndRestore

## The window buttons
- Sidebar docked on the left → they stay in its top row while the bar goes and comes back.
  Test: TopBarTests.aDockedSidebarKeepsTheLightsInItsRowWhileTheBarTravels
- Sidebar hidden, or on the right → they ride in the bar as it goes, and go with it; nothing stays over the page.
  Test: TopBarTests.theLightsGoWithAnAutohideBar
- Borderless page off, in the bar on the page's card → they sit as far from the card's edge as from its top, and the bar's buttons follow them.
  Test: TrafficLightTests.framedTheLightsKeepAsFarFromTheCardsEdgeAsFromItsTop
- Any layout → a window's traffic lights are on screen, or come out with its hidden sidebar.
  Test: TrafficLightTests.theLightsCanAlwaysBeReached
- Full screen → AppKit's title-bar backdrop is hidden, so the real traffic lights come down with the menu bar floating over Zigzag's chrome or the page without a grey strip.
  Test: TrafficLightTests.fullScreenHidesAppKitsTitlebarBackdropAndKeepsTheLights
- If a hidden backdrop gains a control, show it again and leave its visibility to AppKit.
  Test: TrafficLightTests.aTitlebarLayerThatGainsControlsBecomesVisibleAgain
- Full screen with the menu bar up → nothing keeps room for them: the bar's controls start at its edge, and glide over
  as they come down with the menu bar. The same in Zigzag Mini and web apps.
  Test: TrafficLightTests.noRoomForTheLightsInTheBarWhileTheyreOffScreen
- Sidebar hidden with the shorter floating sidebar out → they stay in the bar, beside its controls.
  Test: AppearanceSwitchesTests.theLightsStayInTheBarBesideTheShorterCard

## Command bar search sources
- Settings › Search › Search Includes sits under Search suggestions and above Your Sites. It has one switch each for Open tabs, Favorites, Pinned tabs, Bookmarks, History, Archived tabs and Commands. All seven are on by default. A missing key or value counts as on.
  Test: CommandBarSourcesSettingsTests.searchIncludesSitsAboveYourSitesWithEverySourceOn
  Test: CommandBarSourcesTests.missingKeyAndMissingFlagsMeanOn
- The switches are global for every profile and space. Search data stays profile scoped.
- Turning a source off removes only its rows and skips its work.
  Test: CommandBarSourcesTests.eachSourceFlagHidesOnlyItsOwnRows
- Open tabs off skips tab rows and the recent-tabs empty state. Favorites and pinned tabs off filter the per-profile index without a full scan. Bookmarks off skips the bookmark search.
  Test: CommandBarSourcesTests.flagsFilterTheIndexMemoAndSkipAllOffWork
- Open tabs off also skips the rows for open Zigzag Minis.
  Test: MiniSwitchTests.openTabsOffHidesMinis
- History off skips HistoryLookup pages and completion sites. Archived tabs off skips the archive search. Commands off skips the page context.
  Test: CommandBarSourcesTests.inlineCompletionHonorsEachSourceFlag
- Words with a full-width space between them (東京　天気), as a Japanese or Chinese input method types it → each word is looked for, in every source, as with any other space.
  Test: CommandBarSearchIndexTests.aFullWidthSpaceSeparatesWords
- With every local source off, the bar still opens typed addresses and searches the web.
  Test: CommandBarSourcesTests.eachSourceFlagHidesOnlyItsOwnRows
- Search History, opened from the command bar, still searches history with History off.
  Test: CommandBarSourcesTests.searchHistoryStillSearchesHistoryWithHistoryOff
- The choices apply on the next query without a relaunch. They persist in the one `CommandBarSources` defaults key. They sync with the other search settings and travel in Zigzag backups.
  Test: CommandBarSourcesSettingsTests.togglesPersistAndTakeEffectWithoutARelaunch
  Test: CommandBarSourcesTests.defaultSourceReadsLiveChangesWithoutRelaunch
  Test: CommandBarSourcesTests.syncAndBackupCarryTheFlags
