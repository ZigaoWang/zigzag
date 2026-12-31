# Spaces

## Making and switching
- New Space (⌥⌘N, or + in the sidebar) → a space at once, in the next unused palette color on glass (Slate, Fern, Coral first), with its editor open to name it.
  Test: SpaceDefaultColorsTests.defaultIsTheColorTheSpaceWasMadeWith
- Esc while that new space is being named, before you change anything → the space is gone, you're back where you were, and ⌘Z undoes what you did before it. Named or changed, it's kept.
  Test: EverydayFlowsTests.escOnANewSpaceLeavesTheChangeBeforeItToUndo
- A palette color you picked for a space counts as used → the next new space gets another, and New Profile takes the color the space shows.
  Test: SpaceDefaultColorsTests.aNewSpaceDoesntRepeatAColorYouPicked
  Test: SpaceDefaultColorsTests.aSpacesOwnProfileTakesTheColorItShows
- Click the dot of the space you're in, in the sidebar or the screen edge's → its editor opens; again → it closes. A double-click leaves it open. A space's row in Settings › Spaces opens and closes it the same way.
  Test: SpaceEditorTests.itsSpacesDotClosesIt
  Test: SpaceEditorTests.itsRowInSettingsClosesIt
  Test: EdgeSidebarTests.theSpacesDotClosesItsEditorInThePanel
- Open that dot's menu, or the row's, with the editor open → the editor closes, and Edit Space… in the menu opens it again; with a finger held as with a right-click.
  Test: SpaceEditorTests.aFingersMenuClosesItToo
- Delete the whole name in the space editor → the space has the name it had when the editor opened, not its first letter; a profile made for it there too.
  Test: SpaceEditorTests.anEmptiedNameIsTheOneItHad
- Rename a space in another window or on another Mac while its editor is open → the editor shows the new name, and closing it keeps that name. A space just made stays too, even when Esc closes its editor.
  Test: SpaceEditorTests.aNameGivenElsewhereShowsAndStays
  Test: SpaceEditorTests.escKeepsANewSpaceNamedElsewhere
- Click another space's dot with an editor open → it closes, keeping what you did, and you go to that space; dragging a dot closes it too.
  Test: SpaceEditorTests.anotherSpacesDotClosesItAndGoesThere
- ⌃1–⌃9 → that space; a number with no space does nothing.
  Test: NumberHintsTests.spaceNumbersGoToTheirOwnSpaceAndNinthIsTheNinth
  Test: EverydayFlowsTests.switchingSpacesByKeysShowsThatSpacesTabsAndSelection
- ⌥⌘→ / ⌥⌘← → next or previous space, stopping at the ends.
  Test: MenuShortcutsTests.optionCommandArrowsGoThroughTheSpacesAndStopAtTheEnds
  Test: EverydayFlowsTests.switchingSpacesByKeysShowsThatSpacesTabsAndSelection
- Swipe sideways on the sidebar → the next space slides in with your fingers, its color blending in; calling it off goes back.
  Test: SpaceSwitchLookTests.aSwipeBlendsWithTheFingersAndCallingItOffGoesBack
  Test: EverydayFlowsTests.swipingTheSidebarShowsTheNextSpace
- Mid-swipe, the window is one surface: its color, or its glass and wash, blends across all of it from one space's to the next with the fingers, never split into strips. Each space's list keeps its own light or dark and colors, sliding inside the sidebar, off the window's edge or under the page; the address belongs to its space as the rows do: each space's own field, in its own light or dark and showing the page its tab is on, slides with its list, the one coming in beside the one going out, never faded, swapped or redrawn on the way. The row of buttons above it, the bottom bar's buttons and dots and the favorites stay put and never fade away: their ink and the favorites' look move from this space's light or dark to the next's continuously with the fingers, as the color under them does, back and forward showing as on or off as the page there is, and the favorite you're on there lit, so held at the end they look as they will once landed, and going back and forth never flickers. Letting go, however quickly, the rest of it rides the lists' own settle: the controls and the window's color have turned the moment the lists arrive, and nothing changes after. A swipe keeps the display's frame rate: no frame is dropped while the fingers move or as it lands. Nothing else switches at a point either: the gradient turns between the two angles and the grain keeps its texture. The glass keeps the window's rounded corners on every frame. With a see-through space on either side, the glass is under the whole window while pages slide, so nothing behind it shows sharp between or beside them. Clear glass is the same live glass, at the same size, kind and strength, before, through and after a swipe: nothing about it changes as the fingers lift or the landing ends.
  Test: SpaceSwipeShots.crossingHalfwayNeverJumps
  Test: SpaceSwitchLookTests.theFloatingSidebarFollowsTheWashAtLift
  Test: SpaceSwipeShots.releasingOverTheWidenedSidebarNeverFlashes
  Test: SpaceSwitchLookTests.aSwipeDrawsEachSpaceInItsOwnColors
  Test: SpaceSwitchLookTests.aSwipeSlidesTheNextSpacesPageIn
  Test: SpaceSwipeShots.aSwipeIsOneSurface
  Test: SpaceSwipeHandOver.theGlassStaysOneLiveSurfaceThroughASwipe
- Mid-swipe, the next space's page slides in beside the page with the fingers as a card: its selected tab's picture; a tab in a split shows its pages each where it sits, as its card rests: the page's strip above it as the card has it (none with the bars turned off, or for a strip up in the bar above the page), and the page's picture under it at the page's own frame. Nothing of a split appears, moves or changes size as the fingers lift or the landing ends, coming in or going out. An empty space has no card: its wordmark stays in the middle and fades, the one going out as the one coming in fades in, under any card sliding over it. Letting go or calling it off finishes the same moves and fades with no jump, and the page stays live. As the pictures hand over to the live window, nothing changes in brightness or transparency: an empty space's wordmark never shows twice over itself, and the page going out takes its shadow out of the page's column with it.
  Test: SpaceSwitchLookTests.aSwipeSlidesTheNextSpacesPageIn
  Test: SpaceSwitchLookTests.aSwipeDrawsASplitsStripsAsTheyRest
  Test: SpaceSwitchLookTests.aSplitsPictureMatchesItsCardsInEveryWindowLayout
  Test: WordmarkPlaceTests.everyWordmarkSitsOnTheSamePixels
  Test: WordmarkPlaceTests.aSwitchMidSwipeLeavesNoPictureBehind
  Test: EverydayFlowsTests.aSpaceSwipeLeavesThePageLive
  Test: SpaceSwipeShots.aSwipeIsOneSurface
  Test: SpaceSwipeHandOver.lettingGoHandsOverWithNoStep
- Mid-swipe the lists and pages follow the fingers one to one, with no work per move beyond moving them: every move takes a few milliseconds at most on the main thread. While the window is still, the spaces either side are made ready (their lists, their pages' pictures, the glass), so the first move only moves things. Letting go, the lists and the pages carry on at once from where the fingers left them, on one spring, before the switch's own work, to or from an empty space too.
  Test: SpaceSwipeShots.aSwipeKeepsUpWithTheFingers
- Swipes in a row: one started while the last is still landing picks the window up from where it is, with no jump, and a flick moves a space the way the fingers went, so quick swipes in a row move through several spaces, one each. At the first or last space a swipe gives a little and comes back.
  Test: SpaceSwipeShots.swipesInARowEachMoveASpace
  Test: BookmarkFolderTests.swipeLandsPastAThirdOrOnAFlick
- With one space there's nothing to swipe to → a sideways swipe on the sidebar moves nothing, open, folded or out from the screen edge. AI Apps' space beside yours is one to swipe to.
  Test: OneSpaceSwipeTests.theOpenSidebarStaysStill
  Test: OneSpaceSwipeTests.theFoldedSidebarStaysStill
  Test: EdgeSidebarTests.withOneSpaceASwipeOnThePanelMovesNothing
- On a Force Touch trackpad a swipe taps once as the fingers pass the point where letting go would switch, and once more going clearly back under it; none at the first or last space, and none again as it lands.
  Test: BookmarkFolderTests.swipeTapsOnceAtTheLandingPoint
- On screen, every corner of the window stays as round as at rest through a swipe, glass or solid, and where a sliding page meets the sidebar its corners stay round as the resting page's.
  Test: SpaceSwipeShots.cornersStayRoundOnScreen
- Pulled all the way over with the fingers still down, the window already looks as it will once let go: letting go changes nothing on screen but the window's own buttons.
  Test: SpaceSwipeShots.aSwipeIsOneSurface
- The pages a space swipe slides in and out look exactly like the page card on every frame: its corner radius and curve, its edge and shadows, the content clipped to them, light and dark, with the sidebar docked left or right or hidden, and in a split.
  Test: SpaceSwitchLookTests.theSlidingPagesLookLikeThePageCardEveryFrame
  Test: SpaceSwitchLookTests.aCardApproachingFromAcrossTheWindowKeepsItsShadow
- While a switch slides the lists under a pointer that isn't moving, no row lights up or opens a preview, until the pointer moves; then the row under it lights, with its ×.
  Test: SpaceSwitchLookTests.aSwipeSlidesTheNextSpacesPageIn
- Press a row while a switch still slides the lists → it's the row of the space you went to, never one of the list sliding away.
  Test: SpaceSwitchLookTests.aPressMidSwitchLandsInTheSpaceYouWentTo
- Drag a row while a switch still slides the lists → the switch lands and the row is carried and dropped as usual.
  Test: SpaceSwitchLookTests.aRowPickedUpMidSwitchIsCarried
- Switch by key with the fingers still down mid-swipe → the buttons, dots and favorites take the new space's look at once.
  Test: SpaceSwitchLookTests.aSwitchByKeyMidSwipeEndsTheBlend
- Swipe sideways on a private window's sidebar → nothing moves: it stays in its one space.
  Test: SpaceSwitchLookTests.aSwipeInAPrivateWindowPullsNothingIn
- More rows than fit → the last ones fade at the list's foot, in every layout, until you've scrolled to the end.
  Test: SpaceSwitchLookTests.theListFadesAtItsFootWhileMoreRunOnUnderIt
- Switch spaces → the window takes the new space's color before its page shows.
  Test: SpaceSwitchLookTests.aSwitchSaysTheSpaceBeforeThePage
- A space's row in Settings › Spaces → says how many pinned and open tabs it has, counted in every window but private ones, and Empty only when it has none.
  Test: SettingsPageTests.aSpacesOpenTabsAreCountedInEveryWindow

## Colors and looks
- The space editor in a window too short for all of it, or in Settings → it stays inside the window: the wheel shrinks first, then the colors, or the icons, scroll between the name and Profile.
  Test: SpaceEditorPlacementTests.everythingCanBeReachedInAShortWindow
- The window made narrower or wider with the space editor open → it stays beside the sidebar, whichever side that's on, and in Settings by its Edit button.
  Test: SpaceEditorTests.itStaysBesideTheSidebarAsTheWindowResizes
- Use Default Colors in the space editor → the colors it was made with come back; its name, icon and pages stay.
  Test: SpaceDefaultColorsTests.useDefaultColorsPutsBackANewSpacesLook
- Change a space in its editor, close it, then ⌘Z → everything done in it is back as it was, in one step; what changed elsewhere while it was open (a page pinned in another window, a space from iCloud) stays.
  Test: SpaceEditorTests.undoTakesBackOnlyWhatWasDoneInTheEditor
  Test: SpaceEditorTests.eachEditIsTakenBackByItself
  Test: SpaceEditorTests.undoLeavesASplitResizedElsewhere
- Delete a space on another Mac or in another window while its editor is open here → the editor closes, and ⌘Z doesn't bring the space back.
  Test: SpaceEditorTests.aSpaceDeletedElsewhereStaysDeleted
- Delete a space → it goes at once, its tabs and open pinned pages with it, and a toast offers Undo. ⌘Z brings it back with its tabs in order, its open pinned pages open at the page each was on, and you on the page you were on, in a second window sharing its tabs too.
  Test: SidebarRowMenuTests.aDeletedSpacesTabsComeBackInAFewRedraws
  Test: SidebarRowMenuTests.aDeletedSpacesPinnedPagesComeBackOpen
  Test: SidebarRowMenuTests.aDeletedSpaceComesBackAtYourTabInTheSecondSharingWindow
- Delete a space with a page in it that has changes it may lose, in any window → that page comes to the front and asks “Leave this page?” first; Stay keeps the space and everything in it.
  Test: LeavePageTests.deletingASpaceAsksAndStayKeepsIt
- Choose another picture for a space's empty page, or Remove it, then ⌘Z → the picture is back. One no space uses is deleted the next time Zigzag opens.
  Test: EmptyPageTests.undoingRemoveFindsThePictureAgain
  Test: EmptyPageTests.pruneKeepsOnlyPicturesASpaceNames
- Your spaces' file can't be read, so it's set aside and Zigzag starts fresh → the pictures it names stay, there when you put it back; its live folders keep what you've read until the next time Zigzag opens.
  Test: EmptyPageTests.pruneKeepsThePicturesOfALibrarySetAside
  Test: LiveFoldersTests.goneFoldersAreForgottenOnlyWhenTheLibraryWasRead
- A space's color changed while Settings is open in it → the switches and boxes that are on and the chosen section take it at once.
  Test: SettingsPageTests.switchesTakeTheSpacesNewColorAtOnce
- Transparency above 0 → the desktop shows through and the color thins, never below half; with Reduce Transparency on, it stays solid.
  No test yet.
- Glass in the editor → Clear or Frosted on macOS 26 and later, usable once Transparency is above 0; Clear is the default.
  No test yet.
- Frosted → the window stays opaque; only clear glass makes it see-through.
  Test: SidebarSlideTests.onlyClearGlassMakesTheWindowSeeThrough
- Clear glass → the see-through window keeps its shadow and is never wholly clear, so the window server doesn't redraw it every frame; the background left is too faint to see.
  Test: SidebarSlideTests.aSeeThroughWindowIsNeverWhollyClear
- Transparency at the most on clear glass → the desktop shows through, blurred, under only the space's thin wash; the glass adds no gray or tint of its own.
  Test: SidebarSlideTests.theMostTransparentClearSpaceShowsTheDesktop
- A window sitting still → no animation that never ends, shown or hidden, and nothing asks for HDR.
  Test: SidebarSlideTests.anIdleWindowHasNoEndlessAnimationsAndNoHDR
- The update card's bar → slides only while it shows and has no size to fill to; with Reduce Motion it stands still and dimmed instead.
  Test: SidebarSlideTests.theUpdateBarSlidesOnlyWhileItShows
  Test: SidebarSlideTests.theUpdateBarStandsStillWithReduceMotion
- Clear in Low Power Mode → shows frosted instead, and the editor says why under Glass until you turn it off. On battery alone it stays clear.
  Test: SidebarSlideTests.theEditorSaysWhenClearShowsAsFrosted
  Test: SidebarSlideTests.onlyLowPowerModeFrostsTheGlass
- Pick a preset with a finish (Stone's linen, Smoke's or Coral's grain) → the finish comes with it; a plain preset takes it off.
  Test: SpacePaletteTests.aPresetBringsItsFinishAndAPlainOneTakesItOff

## Icons in the bottom bar
- Give a space an icon, a symbol or an emoji → its key shows it, with no dot under it.
  Test: SpaceSwitchLookTests.aSpaceKeyWithAnIconHidesItsDot
- Many spaces → the keys narrow down to the icon's size, then the row scrolls.
  Test: SpaceIconSizeTests.manySpacesScrollBeforeIconsShrink
- Scroll that row → it stays where you put it while pages load or play; going to another space, moving the one you're in or changing the row's width brings the one you're in back into sight.
  Test: SpaceSwitchLookTests.aScrolledRowOfSpacesStaysPut
- Drop a tab where a key has scrolled out of sight, on + or Downloads → that space doesn't take it.
  Test: SpaceSwitchLookTests.aSpaceScrolledOutOfSightTakesNoDrop
- Drag a space's key along the bar → the space moves where the bar showed.
  Test: SpaceReorderTests.aDropMovesTheSpaceWhereTheBarShowed
- The same, or VoiceOver's Move Left and Move Right, with AI Apps' space there too, which your bar leaves out → the space still goes where the bar showed, and one dragged in Settings › Spaces where the line showed. Dropped last, it goes right after the last space listed.
  Test: HeadlessWindowSpacesTests.yourSpacesMoveWhereTheBarShowsWithTheirsAmongThem
  Test: SpaceReorderTests.aPlaceAlongTheBarIsBesideTheSpaceShownThere
  Test: SettingsListDragTests.aSpaceLandsWhereTheLineShowsWithAIAppsSpaceThere
- Hover or press a space key → the same washes as the toolbar's buttons; a press shrinks it in place.
  Test: SpaceSwitchLookTests.aSpaceKeyHoversAndPressesInPlace

## Sites that open in a space
- Rules in Settings › Spaces → tried top to bottom; the first enabled rule that matches wins.
  Test: SiteRoutesTests.reorderingChangesWinnerAndWarningsTogether
- Path and Subpaths → matches whole segments on that one host, with or without www.; "github.com/org1" doesn't take /org10 or gist.github.com.
  Test: SiteRoutesTests.aPathRuleCoversTheSitesWWWAddress
- A port in a rule (localhost:3000) → accepted but dropped; the rule covers every port.
  Test: SiteRoutesTests.portsAreAcceptedButDoNotRestrictTheRule
- Type an address, click a link, or open one from another app → it opens in its rule's space, unless you're already there.
  Test: SiteRoutesTests.whatYouDoYourselfIsRouted
- A link from another app that starts Zigzag with nothing to bring back, or comes with no window to go to → its window opens in its rule's space.
  Test: SiteRoutesTests.aLinkThatOpensAWindowOpensInItsSpace
- A link that opens in front, to a page already open in its rule's space, in a tab or pinned → that one comes forward. A link to another part of the page (#section) opens there in a tab of its own.
  Test: SiteRoutesTests.aRoutedLinkGoesToTheOpenPinnedPage
  Test: SiteRoutesTests.aRoutedLinkGoesToThePartOfThePageItNames
- A redirect, script, frame, form, pop-up, back, forward or reload → stays where it is.
  Test: SiteRoutesTests.whatThePageDoesOnItsOwnIsNot
- A link to a sign-in page → stays in the tab that sent you; typed, it still goes to its space.
  Test: SiteRoutesTests.aSignInALinkSendsYouToStaysPut
- A clicked link that redirects to a sign-in, at whatever address (a company's own, by SAML or OpenID Connect) → signs in in that tab, whatever rule covers the sign-in's site.
  Test: ClickedLinkTests.aRedirectToASignInIsNeverRoutedToASpace
  Test: NavigationKindTests.aSignInRequestIsKnownByItsQuery
- A site's Indonesian edition at id. (id.wikipedia.org) → never taken for a sign-in page: a link to it follows its rule or opens beside a pinned page, and it's in the History menu.
  Test: NavigationKindTests.anIndonesianEditionIsNoSignIn
- Click a link that opens a new tab or window in an embed from another site (Watch on YouTube) → it opens in its rule's space.
  Test: SiteRoutesTests.anEmbedsClickedNewWindowIsRoutedLikeALink
- Private windows, Zigzag Mini and site apps → never sent anywhere; Open in Zigzag from Mini is.
  Test: SiteRoutesTests.miniAndAppsKeepTheirPages
- Open in Zigzag from a Mini whose rule's space is on another profile, where the address opens again → a page with changes it may lose asks “Leave this page?” first; Stay keeps the Mini as it was.
  Test: LeavePageTests.openInZigzagAsksWhereARuleLoadsThePageAgain
  Test: LeavePageTests.openInZigzagMovesThePageWithoutAskingOnTheSameProfile
- A link from another app that opens in Zigzag Mini → the Mini is in its rule's space, with that space's profile.
  Test: MiniWindowTests.aLinkFromAnotherAppOpensInItsSitesSpace
- Zigzag Mini opened with no browser window open, and no rule for its link → it's in your first space, never AI Apps'.
  Test: MiniWindowTests.withNoBrowserWindowItsInYourFirstSpace

## Profiles
- New Profile in the space editor → a profile named after the space, holding only that space.
  Test: SpaceProfileTests.aNewProfileForASpaceIsNamedAfterItAndHoldsIt
- Give new spaces their own profile in Settings › Spaces → off by default; on, each new space gets a profile with its name and color.
  Test: SpaceProfileTests.aNewSpaceCanComeWithItsOwnProfile
- Spaces all on one profile → no space names it, even with other profiles kept; with spaces on two or more, every space says which it's on.
  Test: SpaceProfileTests.withOneProfileNothingNamesIt
  Test: SpaceProfileTests.aProfileNoSpaceIsOnNamesNothing
- The profile's name by the space's name in the sidebar → a click opens Settings › Profiles.
  Test: SidebarSideTests.theProfilesNameOpensProfiles
- Delete a space with a profile of its own → nothing asks; the profile and its data stay in Settings › Profiles, where you can remove it, so ⌘Z brings the space back whole.
  No test yet.
- Drag a profile in Settings › Profiles → it moves among the profiles after the first, which stays first; the order is saved and used wherever profiles are listed: a space's Profile menu, Move to Space, Settings and Import.
  Test: ProfileListSettingsTests.theOthersDragAmongThemselvesAndTheFirstStaysFirst
  Test: ProfileDirectoryTests.aProfileMovesAmongTheOthersAndTheFirstStaysFirst
  Test: ProfileDirectoryTests.movingKeepsTheColorsAPlaceGave
- The picture at the top of a profile's sheet → the icon choices; a symbol or an emoji shows in place of the person wherever the profile's picture shows, and a profile without one shows the person as before.
  Test: ProfileListSettingsTests.anIconShowsWhereThePersonWasAndNoneLooksAsBefore
  Test: ProfileListSettingsTests.theSheetShowsTheIconInItsHeadingAndKeepsIt
- Profiles.json from before profiles had icons → reads with none, nothing else lost.
  Test: ProfileDirectoryTests.anIconSurvivesTheFileAndAnOldFileReadsWithout

## Sidebar
- Sidebar position in Settings › Sidebar, or View › Move Sidebar to Right → Left or Right; Left until changed.
  Test: SidebarSideTests.sidebarPositionIsALeftRightMenuOnTheSamePreference
- Settings › Sidebar › Space names off (on as it starts) → the space's name goes from above its tabs, in the open and screen-edge sidebars, and the rows move up into its place; the profile's name beside it goes too. The folded column has no name there either way: its space stays at the foot. The spaces a swipe brings in have none either. A private window still says Private.
  Test: SpaceNameTests.offTheRowsCloseUpAndOnTheyAreAsTheyWere
  Test: SpaceNameTests.aSpaceComingInHasNoNameEither
  Test: SpaceNameTests.aPrivateWindowStillSaysPrivate
  Test: EdgeSidebarTests.withSpaceNamesOffThePanelsRowsCloseUp
- With names off → Large space names isn't offered, and a right-click on the sidebar's empty space has Hide or Show Pinned Tabs and Sort Alphabetically, which are in the name's own menu otherwise. A drop at the list's top still pins first.
  Test: SpaceNameTests.largeSpaceNamesIsOfferedOnlyWithTheName
  Test: SpaceNameTests.whatItsMenuHadIsInTheSidebarsOwn
  Test: SpaceNameTests.dropsStillReachThePinnedTabs
- Sidebar size in Settings › Sidebar → Small, Medium, Large or Custom, a whole percentage from 80 to 150.
  Test: SplitRowAlignmentTests.theCustomSizeIsAWholePercentageWithinItsRange
- ⌃S → closes the sidebar, folding or hiding it as Settings › Sidebar › When the sidebar is closed says, or opens it;
  while it's hidden, its toggle sits in the bar above the page.
  Test: TopBarTests.theSidebarsToggleIsInTheBarOnlyWhileTheSidebarIsHidden
- Pointer at the sidebar's edge of the window while it's hidden → it slides out once, and back when you leave it.
  Test: SidebarEdgeRevealTests.runningOnPastTheEdgeAndComingBackBringsItOutOnce
  Test: EverydayFlowsTests.theFloatingSidebarComesOutStaysForItsMenuAndGoesAfter
- A menu opened from the sidebar while it's slid out (a row's, the +, a space's, a favorite's, the address's), its icon picker, or a row being renamed → it stays out with the pointer anywhere; once that's gone, it stays if the pointer is on it and slides back if not. The shorter floating sidebar and the screen-edge sidebar do the same.
  Test: SidebarMenuHoldTests.aRowMenuKeepsItOutWithThePointerAway
  Test: SidebarMenuHoldTests.closedWithThePointerAwayItGoesBack
  Test: SidebarMenuHoldTests.closedWithThePointerOnItItStays
  Test: SidebarMenuHoldTests.escAndAnItemChosenLetItGo
  Test: SidebarMenuHoldTests.anAppKitMenuFromItHoldsItUntilItEnds
  Test: SidebarMenuHoldTests.theShorterSidebarIsHeldTheSameWay
  Test: EverydayFlowsTests.theFloatingSidebarComesOutStaysForItsMenuAndGoesAfter
- Hover and press on sidebar rows and buttons → visible on every space color, white and black included, light and dark.
  Test: ContrastTokensTests.hoverShowsOnEverySpace
- A light custom color while the Mac is dark, or a deep one while it's light → the window is light or dark as the color is, so the sidebar's words read at 4.5:1 or more and its icons and dots at 3:1, whole or folded.
  Test: PageSurfaceTests.theSidebarReadsOnACustomColorAgainstTheMacsMode
  Test: PageSurfaceTests.aGradientsWordsAgreeWithItsWindow
