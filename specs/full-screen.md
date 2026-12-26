# Full screen in a page

A page's full-screen request (a player's button, a video's own, `f` on YouTube) is the browser's. Settings › Tabs ›
Full screen videos fill, and a site's choice in Site Controls, decide where it goes. The expand button over a filled
page is the one hand-off to WebKit's own full screen.

## The Page
- A page asks for full screen → its element fills the page's own area, with the bar and sidebar still there, and no
  Space.
  Test: PageFullScreenTests.theElementFillsThePageAndThePageIsTold
- A page in a split asks → it fills its pane.
  Test: WholeScreenLayoutTests.theWholeScreenTakesTheBrowserSpaceOnlyAlone

## The Whole Screen
- A page on its own asks → it fills the page, and a windowed browser goes into its own full-screen Space, as with
  Enter Full Screen. The page stays in the browser's window.
  Test: WholeScreenLayoutTests.theWholeScreenTakesTheBrowserSpaceOnlyAlone
- A browser already in full screen, or on its way in or out → it stays as it is; only a windowed one enters its Space.
  Test: WholeScreenLayoutTests.theSpaceIsTakenOnlyFromAWindowedWindow
- A page in a split asks → it fills its pane; no Space.
  Test: WholeScreenLayoutTests.theWholeScreenTakesTheBrowserSpaceOnlyAlone
- While the page has it → the sidebar and bar are out of the way; the pointer at the top brings nothing down; Esc ends
  it; ⌘L or ⌘T bring the bar down while the keyboard is in it, and ⌘F finds on the page as always.
  Test: WholeScreenLayoutTests.hoveringTheTopShowsNoBar
- The bar down over the page → it is solid, in the page's color or the card's, so nothing on the page shows through
  it; the expand button moves down under it.
  Test: FullScreenBarTests.theBarIsSolidAndNothingOverlapsIt
- A panel from the bar is open, or the keyboard is in it → the bar stays down.
  Test: WholeScreenLayoutTests.theBarComesDownFromTheTop
- While the page has it → the address is in the bar, whatever Settings › Appearance says.
  Test: WholeScreenLayoutTests.theAddressStaysInTheBarWhileThePageHasTheWholeScreen
- Show Sidebar (⌃S) while the page has it → the sidebar slides out over the page; its setting stays as it was.
  No test yet.
- Esc, or the page's own exit → the page leaves, and the browser leaves the Space if the page took it there. One that
  was in full screen already stays.
  Test: PageFullScreenTests.escLeavesAndSoDoesZigzag
- View › Exit Full Screen (⌃⌘F) → the browser leaves its Space and the page leaves full screen with it.
  No test yet.
- Switch to another tab → the page leaves its full screen and the Space is given back.
  Test: WholeScreenLayoutTests.theWholeScreenEndsWhenThePageIsNoLongerAlone
  Test: WholeScreenLayoutTests.aVideoYouLeaveLeavesItsFullScreen
- Close the only tab while its page has it → the sidebar and bar come back around the empty page and the Space is given
  back.
  Test: WholeScreenLayoutTests.closingTheOnlyTabEndsTheWholeScreen
- The page goes into a split → it keeps its fill in its pane and the Space is given back.
  Test: WholeScreenLayoutTests.theWholeScreenEndsWhenThePageIsNoLongerAlone
  Test: WholeScreenLayoutTests.aVideoThatGoesIntoASplitKeepsItsFill
- New Split View on that page, with an address, a search or a page from History or Bookmarks → the same.
  Test: WholeScreenLayoutTests.newSplitViewBesideAVideoKeepsItsFill
- With tabs shared between windows, choose the tab in another window → the page goes there, and the window it left gives
  the Space back, its sidebar and bar around Show Here.
  Test: WholeScreenLayoutTests.aVideoTakenByAnotherWindowEndsTheWholeScreenHere
- Leave Zigzag for another app → the video stays in its page, not in the mini player.
  No test yet.
- Quit while the page has the Space → the window comes back windowed.
  Test: WholeScreenLayoutTests.aSpaceThePageTookIsntSaved
- macOS can't start the Space → the chrome comes back and the page keeps its fill in the window.
  No test yet.
- A page in the mini player asks → WebKit's own full screen.
  Test: WholeScreenLayoutTests.aPageOffScreenGoesToWebKit
- A page in a web app window or Zigzag Mini asks → WebKit's own full screen.
  No test yet.
- A page in a pop-up's window (a pop-out player) asks → WebKit's own full screen; with The Page, it fills the window.
  Test: PageFullScreenTests.aPopUpsFullScreenIsWebKits

## Both
- The setting or a site's choice changes → the window hears it; a page with The Whole Screen set to The Page gives
  the Space back and keeps its fill.
  Test: PageFullScreenTests.aChoiceChangeTellsTheWindow
- The window hears when a page fills and when it leaves.
  Test: WholeScreenLayoutTests.theWindowHearsWhenAPageFillsAndLeaves
- A floating mini player on another Space, then a move to a new Space → its panel follows onto the new Space as a
  non-activating panel on one Space, never joining every Space at once, so the browser's full-screen window stays in
  its own Space and Zigzag isn't brought forward there (#1033).
  Test: PictureInPictureFloatTests.theMiniPlayersPanelLivesOnOneSpaceAndMovesToTheActiveOne
- The page script carries neither the setting nor the site list; whatever the setting, a page's request is filled by
  it, not WebKit.
  Test: PageFullScreenTests.theScriptIsOurs
  Test: PageFullScreenTests.thePageScriptAlwaysFillsThePage
- Esc or exitFullscreen → everything is given back as it was; the page doesn't hear the Esc.
  Test: PageFullScreenTests.escLeavesAndSoDoesZigzag
- The page leaves → it is scrolled to where it was before it filled, and so is a box around the element. After The
  Whole Screen it is scrolled back once more when the window has its old size, unless you scroll or press something
  first, or the page scrolls itself. A page that scrolled itself or went to another address while it was filled stays
  where it is.
  Test: PageFullScreenTests.leavingGoesBackToWhereThePageWasScrolled
  Test: PageFullScreenTests.thePageIsScrolledBackOnceTheWindowHasItsOldSize
  Test: PageFullScreenTests.aPageThatMovedOnWhileFilledKeepsItsPlace
- The page takes out what fills it, or puts it where it no longer shows → its full screen ends.
  Test: PageFullScreenTests.anElementThePageTakesOutLeavesFullScreen
  Test: PageFullScreenTests.aPlayerMovedWhereItStillShowsKeepsFilling
  Test: PageFullScreenTests.aFrameOrWhatFillsItTakenOutLeavesFullScreen
- The tab goes to another page, Back and Forward included → the page leaves its full screen: the next one shows with
  the bar and sidebar, and the Space the page took is given back.
  Test: PageFullScreenTests.goingToAnotherPageLeavesFullScreen
  Test: PageFullScreenTests.aNewPageInTheTabIsNeverInFullScreen
- A tab falls asleep while its page fills → it wakes as any page does, with no expand button over it as it loads.
  Test: PageFullScreenTests.aTabThatFallsAsleepLeavesFullScreen
- A video's own full screen button → it fills the same way.
  Test: PageFullScreenTests.aVideosOwnFullScreenFillsThePageToo
- A player in a web component fills the page → its shadow tree is told what fills it, as the document is, so its own
  button leaves.
  Test: PageFullScreenTests.aShadowTreeIsToldWhatFillsThePage
- A page's or a web component's own :fullscreen styles → they are used while it fills, in @layer, @container and nested
  rules too, and in a component for what fills the page inside it.
  Test: PageFullScreenTests.aWebComponentsOwnFullScreenStylesAreUsed
- While a page fills → nothing else on the page draws over the element (a fixed bar, a side column), as in WebKit's
  own full screen.
  Test: PageFullScreenTests.nothingOnThePageDrawsOverTheElement
- A frame with allowfullscreen asks → the page around it fills with the frame, one inside a web component too.
  Test: PageFullScreenTests.aFrameFillsThePageWithItself
  Test: PageFullScreenTests.aFrameInAWebComponentFillsThePage
- A request without a click, or from a frame without allowfullscreen → nothing fills.
  Test: PageFullScreenTests.fillingThePageNeedsAClick
- A page puts its own object where the script's messages go → it hears nothing, so it can't ask in the script's place.
  Test: PageFullScreenTests.aPageCantReadHowItsFullScreenIsTold
  Test: PageFullScreenTests.aFrameWithoutAllowFullscreenCantFillThePage
- A second request from the same click or key, or one after Esc or the page's own exit with no new click or key →
  nothing fills, and it isn't handed to WebKit either; the next click or key gives one more, as in Chrome and Safari.
  Test: PageFullScreenTests.eachClickOrKeyFillsThePageOnce
- Click the expand button → the fill ends and the same element goes to WebKit's own full screen. In The Whole Screen
  the browser gives back the Space it took first; one that was in full screen already stays.
  Test: PageFullScreenTests.theExpandButtonHandsTheElementToWebKitsFullScreen
- The browser in full screen (⌃⌘F) with no page filling itself, Esc → the page has it alone: a site's menu closes and
  the browser stays in full screen, as in Safari and Chrome. ⌘. goes on as before.
  Test: WholeScreenLayoutTests.escInAFullScreenWindowStaysWithThePage
  Test: WholeScreenLayoutTests.escKeyEventsThroughTheWindowStayInFullScreen
  Test: WholeScreenLayoutTests.escThroughTheWindowNeverLeavesFullScreen
  Test: WholeScreenLayoutTests.escAnsweredLateStillStaysInFullScreen
