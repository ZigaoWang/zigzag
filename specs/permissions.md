# Site permissions

## Questions
- A site asks for notifications, the camera, the microphone, your location, your screen or to open an app → a card at the top of its page, Don't Allow first and the main yes last.
  Test: PermissionPromptTests.denyComesFirstAndTheProminentYesLast
- A card with less room under its page's top than it needs (the lower page of a split, a low window) → it moves up, so its answers stay in the window.
  Test: MCPUploadTests.theCardStaysInTheWindow
- A site asks while you type in the command bar, in a window or in Zigzag Mini → the bar stays as it is, and the card comes up once it closes.
  Test: PageQuestionsTests.aQuestionWaitsForTheCommandBar
  Test: PageQuestionsTests.aQuestionInZigzagMiniWaitsForTheCommandBar
- The command bar opens another tab while a question waits for it → the card stays out of sight until you're back on the page that asked. Taking that page to another site puts the question off, and it never shows.
  Test: PageQuestionsTests.aQuestionWaitsForWhatTheCommandBarOpens
- A click on the page with a card up → puts the question off, as Esc and × do, but not in its first half second (a second for an AI app's): the second click of a double-click that brought it up leaves it there.
  Test: PageQuestionsTests.aDoubleClickLeavesTheQuestionItBroughtUp
- Both pages of a split ask, and you answer one → the other's card stays up.
  Test: PageQuestionsTests.answeringOnePanesQuestionLeavesTheOthers
- A site asks to use WebRTC with Protect IP address from WebRTC on → the same card as the rest, Don't Allow and Allow with Remember, and the page reloads into its answer. Allow takes effect on that reload; a page that already has `RTCPeerConnection` can't be handed it back. Allow without Remember holds for that tab until it closes, since the reload that gives it is a new page; a kept Block wins over it, as over every tab's own answer.
  Test: WebRTCChoiceTests.aFreshSiteReadsAsk
  Test: WebRTCChoiceTests.aKeptChoiceReadsBack
  Test: WebRTCChoiceTests.allowWithoutRememberHoldsForTheTab
  Test: WebRTCProtectionTests.theDecision
- A frame from another site, like an ad, asks to use WebRTC → the card names it and the page it's on, as for the camera, with no Remember: Allow holds for that tab, and Don't Allow keeps such frames on that site from asking again until Zigzag restarts. The site's own question and answer stay its own.
  Test: WebRTCProtectionTests.aFrameFromAnotherSiteAsksAsItself
- A page calls `Notification.requestPermission()` → it gets a promise of the answer, never an error, even as it loads.
  Test: WebNotificationsTests.askingReturnsAPromise
- A notification or WebRTC question follows only your own click or key in that page, within five seconds: a page that asks on its own, or right after you used another tab or window, gets no question. A private window still never shows notifications.
  Test: SitePermissionsPolicyTests.aQuestionNeedsRecentInputInItsOwnPage
- Zigzag turned on in System Settings › Notifications after macOS had it off → the next notification from a site, an extension or an AI app's sign-in shows, without a relaunch.
  Test: WebNotificationsTests.turnedOnInSystemSettingsTheyShowAgain
- macOS's own question about Zigzag's notifications put away without an answer → isn't asked again until Zigzag is opened again.
  Test: WebNotificationsTests.macOSAsksOnceUntilAnswered
- A notification clicked → the window its page is in comes forward: the browser window, with that tab selected, the installed app's window, Zigzag Mini, or the browser window a Mini is open over. Swiped away → no window comes forward.
  Test: WebNotificationsTests.aClickShowsTheTabInItsWindow
  Test: WebNotificationsTests.aClickShowsTheInstalledAppsWindow
  Test: WebNotificationsTests.aClickShowsTheMini
- Camera and microphone → two questions, one answer each; a call that wants both gets them only if both are allowed.
  Test: SiteControlsPermissionTests.aRequestForBothTakesTwoAnswers
- A one-day camera grant expires while a pop-up is asking for the microphone → allowing the microphone does not start a call that needs both.
  Test: LiveBlockTests.aPopUpNeedsTheCameraGrantWhenTheMicrophoneQuestionIsAnswered
- Screen sharing → Don't Allow, Share Screen… or Share Window…, then macOS's own picker.
  Test: SitePermissionsPolicyTests.screenSharingOffersThreeActionsAndKeepsThem
- A pop-up window's page asks for the camera, microphone, your location or your screen → the question comes in the window that opened the pop-up, which comes to the front; once it's answered, and any other the pop-up has there, the pop-up is in front again. A request a kept answer settles moves neither window.
  Test: LiveBlockTests.aPopUpsQuestionBringsTheWindowBehindItForward
  Test: LiveBlockTests.aPopUpWithTwoQuestionsComesBackAfterTheLast
  Test: LiveBlockTests.aPopUpsKeptAnswerBringsNothingForward
  Test: LiveBlockTests.aPopUpRaisesTheOpenerOnlyForUnansweredPermissions
- A link to an app (zoommtg:) → Cancel or Open, with "Always allow <site> to open <app>".
  Test: PermissionPromptTests.theAppQuestionPutsCancelFirstAndOpenLast
- A question to open an app waiting in a tab behind → an app link you click in another tab still asks, on the same site too, and so does another site's page that opens its app by itself; the one waiting comes up when you go to its tab.
  Test: ExternalLinkAskingTests.aQuestionInOneTabHoldsUpNoOther
  Test: AppLinkQuestionTests.aQuestionHeldInATabBehindLetsThePageInFrontAsk
- A button that opens an app's link in a new window (window.open to mailto: or zoommtg:) → the question comes on the page you clicked, with its site and its kept answer, and no empty tab or window opens. In Zigzag Mini it asks there, and the window stays open. From a pop-up, it comes in the browser window behind it.
  Test: AppLinkQuestionTests.aClickedWindowOpenAsksOnItsOwnPage
  Test: AppLinkQuestionTests.aClickedWindowOpenInAPopUpOpensNoTab
  Test: AppLinkQuestionTests.aClickedWindowOpenLeavesZigzagMiniOpen
- Open without Always allow → opens the app once; the page's own repeats of the link wait ten seconds from there, a click or the link typed in the address bar opens it at once.
  Test: AppLinkQuestionTests.openForThisTimeOpensTheAppOnce
  Test: SitePermissionsPolicyTests.aPagesAppAnswerSpeedsNoRunOfLaunches
- A link you click or type that no app on the Mac opens (wemeet: without Tencent Meeting) → a notice over the page naming the kind of link, in a tab, Zigzag Mini or an installed app; a page's own redirect to one → nothing.
  Test: PageLinkTests.aLinkNoAppOpensSaysSoOnlyWhenYouAskedForIt
- A pop-up the page opens without a click → asks where: this tab, a new tab or Zigzag Mini, or not at all; a clicked one opens at once.
  Test: SitePermissionsPolicyTests.everyPopupActionIsADistinctStandingAnswer
- The pop-up question's filled answer → one click (or Return) answers with the choice it shows.
  Test: PermissionPromptTests.aClickOnTheMainPartAnswersWithTheShownChoice
- The chevron beside it → opens the other choices without answering; one click on a choice answers with it.
  Test: PermissionPromptTests.aChoiceFromTheMenuAnswersWithIt
- Either part in the question's first half second → takes no click.
  Test: PermissionPromptTests.theFirstHalfSecondTakesNoClickOnEitherPart
- A download → no question by default; with asking turned on in Settings, a site's first download asks.
  Test: SitePermissionsPolicyTests.askingBeforeADownloadIsOffByDefault

## Location
- Allow on a location question → the first time, macOS asks once whether Zigzag may use your location and lists it under Location Services; the page then gets your position.
  Test: PageLocationTests.eachPoolGetsTheSourceOnce
- Location Services off for the whole Mac, or refused for Zigzag → the page gets an error at once, not a wait that never ends.
  Test: PageLocationTests.locationServicesOffForTheMacAnswersWithAnError

## What's kept
- Camera, microphone, location, notifications and screen sharing questions → Remember is replaced by the duration dropdown: This time, For One Day or Always on this site. It starts at Always on this site for notifications, camera, microphone and location, and This time for screen sharing; private windows and places the site can't remember show only This time. The underlying per-question defaults are unchanged. AI Apps/headless profile pages ignore temporary grants like kept answers and store none.
  Test: PermissionPromptTests.aScopeQuestionOffersThisTimeOneDayAndAlways
  Test: PermissionPromptTests.aScopeDropdownIsVisibleWithDefaultAndHidesRemember
  Test: PermissionPromptTests.aPrivatePromptShowsNoScopeAndKeepsThisTime
  Test: PermissionPromptTests.aHeadlessPromptRecheckIgnoresTemporaryGrant
  Test: SitePermissionsPolicyTests.aHeadlessProfileDoesNotReadTemporaryGrant
  Test: PermissionPromptTests.chromeKeptQuestionsStartWithRememberChecked
- Other questions that keep an answer (downloads, pop-ups and the rest) → keep the Remember checkbox; it starts unchecked for downloads and pop-ups.
  Test: PermissionPromptTests.aUnsupportedPromptKeepsRemember
- Answer without Remember → it holds for that page until it navigates or reloads; nothing is kept for the site.
  Test: SiteControlsPermissionTests.aQuestionsAnswerHoldsForThePageOnly
- Answer with Remember → Allow or Don't Allow is kept for the site.
  Test: SitePermissionsPolicyTests.alwaysStoresADenyToo
- A page that checks a permission before asking for it (`navigator.permissions`) → camera, microphone, location and notifications answer as a request would, without a question: allowed, or that you'd be asked. A page has to have asked before WebKit tells it of a Block.
  Test: LiveBlockTests.aPageThatChecksFirstHearsTheKeptAnswer
  Test: LiveBlockTests.aCheckIsAnsweredAsARequestWouldBe
- A site is its scheme, host and port → http and https, or localhost:3000 and :3001, keep their own answers.
  Test: SiteOriginPermissionTests.anAnswerStaysWithItsOrigin
- A frame from another site → asks as itself on that page; the page's Block holds it back, the page's Allow never lets it in.
  Test: SiteControlsPermissionTests.aFrameFromElsewhereOnlyFollowsBlock
- Always allow on an app question → that one app; Don't Allow stays with its app; a Block for the site covers every app.
  Test: SiteControlsPermissionTests.anAnsweredDenyStaysWithItsApp
- A profile keeps its own answers → a grant kept in one profile is not in force in another; the site is asked there. Reset Permissions and Reset All… forget only the profile they're in, while a deleted download rule forgets its kept answers in every profile.
  Test: SitePermissionsPolicyTests.eachProfileKeepsItsOwnAnswers
  Test: SitePermissionsPolicyTests.resettingOneProfileLeavesAnothersAnswers
  Test: SitePermissionsPolicyTests.migrationAndDeletionWorkOnTheProfileThatNamesTheStore
- An answer kept when answers were one list for every profile → every profile there was then keeps it, so nobody is asked again; a profile made later starts with none.
  Test: SitePermissionsPolicyTests.answersKeptBeforeStayWithEveryExistingProfile

## Changes while a page is open
- A permission changed to Block, in Site Controls or by answering Don't Allow with Remember → the site's pages that are open lose it at once, without a reload, in every frame, Mini, installed app and pop-up: the camera and microphone end, location watches end with the permission error and new requests fail a moment later, WebRTC's calls close and new ones are refused, and notifications go.
  Test: LivePermissionsTests.whatCanBeCutLive
  Test: LivePermissionsTests.aBlockReachesThePagesOfThatSiteOnly
  Test: LivePermissionsTests.aBlockClosesTheCallsThatAreUp
  Test: LiveBlockTests.aBlockEndsTheCamera
  Test: LiveBlockTests.aBlockReachesEveryFrame
  Test: LiveBlockTests.aBlockReachesAPopUpsPage
  Test: LiveBlockTests.aBlockReachesAnInstalledAppsPage
  Test: LiveBlockTests.aRememberedDontAllowReachesOtherTabs
  Test: LiveBlockTests.aFrameThatGoesAwayIsForgotten
- Don't Allow with Remember from a call embedded in the page → kept for it, and nothing open is cut, so the page's own call goes on.
  Test: LiveBlockTests.aRememberedDontAllowReachesOtherTabs
  Test: LocationBlockTests.theGuardStopsAPagesWatch
  Test: LocationBlockTests.aBlockEndsAWatchThatIsRunning
- The camera, microphone or notifications allowed for this page only, then changed to Block → the page's own answer goes too, so changed to Ask later it's asked rather than let in.
  Test: LivePermissionsTests.aBlockEndsTheAnswersGivenOnThePage
- Allow with Remember for the site, with a Don't Allow kept for something embedded on its pages → the site's open pages get it, and the embedded one stays refused.
  Test: LivePermissionsTests.anEmbeddedFramesNoLeavesTheSitesAllow
- A kept Block for WebRTC → it wins over any tab's own answer, which goes.
  Test: LiveBlockTests.aKeptBlockBeatsATabsOwnWebRTCAnswer
- Click a link that opens a new tab, to a site with another WebRTC answer → the page you clicked it in keeps its own.
  Test: ClickedLinkTests.aLinkForANewTabLeavesThisPagesSettingsAlone
- On the open page, the refusal is the page's own guard and best effort against a page set on getting around it; the kept Block holds from the page's next load. Best effort; nothing on `window`: what it wraps reads as native, with its own name and length, though another frame's `toString` or an error's stack can still tell. A page hooking the built-ins it uses can't stop a Block or watch it.
  Test: LiveBlockTests.theGuardsAddNothingToWindow
  Test: LiveBlockTests.theGuardedFunctionsReadAsNative
  Test: LiveBlockTests.aPageHookingBuiltInsCantStopABlock
  Test: LiveBlockTests.aPageHookingWeakMapSeesNothing
  Test: LiveBlockTests.aBlockedLocationAnswersLaterAndCantBeUndoneByThePage
- A page's own script listing every name and symbol on `window` → none names Zigzag, whatever Zigzag's scripts do in the page.
  Test: PageZigzagNamesTests.aTabsPageFindsNoZigzagNamesOnWindow
- A page asking `window.webkit.messageHandlers` for a name Zigzag's page scripts used before (#804) → not there: each handler is named at random when Zigzag starts, and the ones the page's scripts use still answer.
  Test: PageZigzagNamesTests.aTabsPageFindsNoOldZigzagHandlerNames
- A page listening for the events the notification answers and dark pages went by before → hears nothing: their names are made at random when Zigzag starts too.
  Test: PageZigzagNamesTests.aTabsPageHearsNoOldNotificationEvents
  Test: DarkReaderTests.aPageHearsNoOldProxyEvent
- Changed to Allow → location works again on the open page; the camera and microphone are given on the page's next request, and WebRTC on its next load.
  Test: LocationBlockTests.theGuardComesOffAgainForAnAllowedSite
- Changed to Ask, or Reset Permissions → for kept answers nothing the page holds ends, and it's asked on its next request, except for location after a Block, below. When Ask or Reset Permissions removes an active one-day grant, the one-day expiry/revoke rules apply instead: camera and microphone end, location watches end, notifications go, screen sharing stops applying to new requests only, and that permission's page-only answers are cleared. Reset Permissions also forgets every open tab's own WebRTC answer for the site. A notification or WebRTC question you put off may come again.
  Test: LivePermissionsTests.onlyABlockTakesSomethingAway
  Test: LiveBlockTests.resetForgetsEveryTabsOwnWebRTCAnswer
  Test: LivePermissionsTests.aOneDayGrantRevokeCutsActiveUse
- Forget on a site, or Reset All…, in Settings › Privacy → the site's open pages hear it at once, as when each permission is changed to Ask. An answer given for one page only stays, except when the removed answer is that permission's one-day grant: then that permission's page-only answers for the site are cleared too so it asks again, and an active one-day grant ends camera, microphone, location and notifications use while screen sharing stops applying to new requests; a tab's own WebRTC answer stays.
  Test: LivePermissionsTests.forgettingInSettingsReachesTheOpenPages
  Test: SitePermissionsPolicyTests.aOneDayGrantExpirySignalsAndClearsPageAnswers
  Test: SitePermissionsPolicyTests.aOneDayGrantRevokeReturnsToAskAndSignals
- Location changed to Block, then to Ask → an open page that hasn't asked for it since it loaded asks on its next request, without a reload. One that has stays refused until it loads again, so an earlier Allow never comes back without a question.
  Test: LocationBlockTests.askAfterABlockLetsThePageAskAgain
  Test: LocationBlockTests.askAfterABlockNeverBringsBackAnEarlierAllow
- Notifications changed while the site's page is open → its `Notification.permission` follows without a reload, so after a Block, Ask lets it ask again. So does Reset Permissions, after an answer given for the page only too.
  Test: LiveBlockTests.anOpenPageHearsItsNotificationAnswerChange
  Test: LiveBlockTests.resetPermissionsLetsThePageAskForNotificationsAgain
- Location changed to Allow or Ask after a Block → every frame on the site's open pages follows, except one from another site with an answer of its own kept there, which goes by that.
  Test: LocationBlockTests.aFrameFromElsewhereGoesByItsOwnAnswer
- A kept answer changing → leaves the answer kept for the site alone, so the next load is already what you chose, with no question.
  Test: LivePermissionsTests.changingAKeptAnswerSaysWhatChanged
- A permission allowed → one line over the page with the permission's symbol, saying where it can be changed: "Allowed. You can change this in Site Controls."
  Test: PermissionToastTests.aRememberedAnswerSaysItCanBeChanged
- Allowed for this page only → the line says so, and where it can be changed.
  Test: PermissionToastTests.aPageOnlyAnswerSaysItCanBeChanged
- A private window → says nothing, since it keeps nothing.
- WebRTC in Site Controls → Ask, Allow or Block, like every other permission, and its choice reaches the open page the same way. With Protect IP address from WebRTC off, only Allow or Block, since every site has it then.
  Test: WebRTCChoiceTests.itsRowOffersAskLikeEveryOtherPermission
  Test: WebRTCChoiceTests.backToAskForgetsTheKeptChoice
  Test: WebRTCChoiceTests.withProtectionOffItsRowHasNoAsk
- WebKit without its private WebRTC switch → a protection that was on stays on and fails closed: WebRTC is blocked everywhere, Site Controls offers no WebRTC row, and Settings › Privacy says the switch is gone, keeping the switch so protection can still be turned off. With protection off, pages keep WebRTC.
  Test: WebRTCProtectionTests.withoutWebKitsSwitchProtectionIsUnsupported
  Test: WebRTCProtectionTests.withoutTheSwitchPagesHaveNoPeerConnection
  Test: WebRTCProtectionTests.withoutTheSwitchSettingsSaysSo

## Private windows
- Answer in a private window → nothing is kept for the site, Remember or not.
  Test: SitePermissionsPolicyTests.aPrivateWindowKeepsNothing
- Site Controls in a private window → no note of which sites asked.
  Test: SiteControlsPermissionTests.aPrivateWindowNotesNothing
- Ask for WebRTC in a private window → only that tab's own answer goes; nothing kept for the site changes.
  Test: WebRTCChoiceTests.askInAPrivateWindowKeepsTheSitesAnswer
- WebRTC's row in a private window under a Block kept for the site → Block is the only choice, since the tab's own Allow couldn't beat it.
  Test: WebRTCChoiceTests.aPrivateRowOffersOnlyBlockUnderAKeptBlock
  Test: WebRTCChoiceTests.askInAPrivateWindowKeepsTheSitesAnswer
- A click to an installed app’s site in a private window → loads in the browser, asks nothing, and appears in no Site Controls or Settings row.
  Test: InstalledAppLinkTests.theInstalledAppPermissionOffersAskAllowAndBlockOnly
  Test: InstalledAppLinkWindowTests.commandClickAndPrivateWindowLinksStayInTheBrowserWithoutAsking

## Site Controls
- A permission row → shows once the site has asked this session or has an answer kept.
  Test: SiteControlsPermissionTests.noRowUntilTheSiteAsks
- Ask, Allow or Block on a row → Allow and Block are kept for the site; Ask forgets.
  Test: SiteControlsPermissionTests.allowAndBlockAreKeptAndAskForgets
- A kept Allow or Block → wins over an answer given on the page.
  Test: SiteControlsPermissionTests.aKeptChoiceComesBeforeThePagesAnswer
- Reset Permissions → the site asks again for everything, and its rows go.
  Test: SiteControlsPermissionTests.resetReturnsTheSiteToNoRows
- Open in installed app → the installed app link row, with Ask, Allow and Block only, shared with Settings › Privacy › Site Permissions, and never cutting an open page when changed.
  Test: InstalledAppLinkTests.siteControlsAndSettingsShareTheInstalledAppChoice

## Settings › Privacy › Site Permissions
- A kept installed app link choice → listed with the site’s other permissions, changed from here or Site Controls, and kept per profile.
  Test: InstalledAppLinkTests.siteControlsAndSettingsShareTheInstalledAppChoice
- Every choice kept for a site → listed there; a change in Site Controls shows in Settings and back.
  Test: SettingsSitePermissionsTests.aChangeInEitherShowsInTheOther
- Forget on a site's row → every choice made for that site goes; one made for a site it's part of stays, and covers it again. Automatic on its Dark page row does the same for that choice.
  Test: SiteControlTests.forgetOnASubdomainLeavesTheParentsChoices
  Test: SiteControlTests.automaticInSettingsLeavesTheParentsDarkPageChoice
- Reset All… → after asking, every choice made for single sites goes, permissions and the rest; permissions, certificates, extensions turned off and kept cookies go in the profile Settings is showing, and the rest everywhere.
  Test: SitePermissionsPolicyTests.forgetAllClearsBothStores
- Each site → a box headed by its name, how many choices it has and Forget, its choices inside; folded when more than three sites are listed, open otherwise.
  Test: SettingsFoldingTests.eachSiteIsABoxHeadedByItsNameAndHowManyChoices
- A box opened or folded → stays that way while Settings stays open, also when a choice in it changes.
  Test: SettingsFoldingTests.aFoldIsKeptWhileSettingsStaysOpen
- Find a setting matching a choice → that site's box opens to the rows that match.
  Test: SettingsFoldingTests.findASettingOpensTheBoxAMatchIsIn
- A site turned on under Apps on this Mac → listed too, with a switch, also while Settings › Privacy's own switch for it is off.
  Test: SettingsFoldingTests.aSiteThatReachesAppsOnThisMacIsListed
- Custom style's or Zapped elements' ×, Forget or Reset All… → the site's open pages lose the style and show what was hidden at once.
- Eight or more sites → a search beside the heading narrows the list to the sites that match.
  Test: SettingsFoldingTests.manySitesGetASearchOfTheirOwn
- A permission's name or its choice in that search or Find a setting (camera, notifications, block) → every site with a matching choice, each under its own name, its box opened to the rows that match.
  Test: SettingsFoldingTests.aPermissionsNameFindsItsSites
- Zigzag in another language → the names and choices as its rows say them find the sites.
  Test: SettingsFoldingTests.aPermissionsNameFindsItsSitesInItsLanguage
- A box's header → a click, Space, → or ← opens or folds it, ↑ and ↓ move to the box above or below; VoiceOver reads it as a disclosure triangle.
  Test: FoldBoxTests.keysOpenFoldAndMoveBetweenBoxes

## Settings › Privacy › Stored by Websites (Settings › Website Data with more than one profile)
- A site → a box with its cookies and its cache inside, each with Clear… that asks first; the trash still removes everything the site keeps.
  Test: SiteDataListTests.aBoxIsADisclosureTriangleWithItsKindsInside
- Clearing one kind → the site stays listed with what's left, and goes once nothing is.
  Test: SiteDataListTests.clearingOneKindLeavesTheRestListed
- Clearing a site's cookies and its cache → nothing it stored is left, media keys and device IDs included. A site of which only a note about it is left (Screen Time's, or WebKit's that it asks for https) isn't listed.
  Test: SiteDataListTests.clearingBothKindsLeavesNothingToList
  Test: SiteDataListTests.aSiteThatKeepsNothingIsntListed
- Clearing a site's cookies or removing what it keeps → WebKit's own record that the site asks for https goes, as Zigzag's does.
  Test: SiteDataListTests.clearingTakesWebKitsHTTPSRecordToo

## Installed app links
- Settings › General › Installed Apps → stays in Settings even with no apps, with Open clicked links in installed apps off until chosen, kept on this Mac, included in backups and not synced; a change from another window shows when Settings comes back to front, and Find a setting finds it by web app, dock, install application, clicked link and open.
  Test: InstalledAppLinkTests.optInIsOffUntilChosenAndAlwaysShownInSettings
- With that switch on, a plain left click in a browser tab to another site with an installed app on the same profile → asks Open in <App>? with Don’t Allow and Open in <App>, and This time and Always on this site starting at Always on this site; the app matches by scheme, host (case and one leading www. ignored), port (a default port is the same as none; any non-default port must match exactly) and whole path segments before checking whether its bundle is installed, choosing the longest path, then the lowest address, name and id; an open window comes forward at the link and a new window starts at it, even after the app’s previous window closed or while launch waits on the old small app.
  Test: InstalledAppLinkTests.aFirstClickAsksToOpenInTheAppAndCanBeRemembered
  Test: InstalledAppLinkTests.matchingNeedsAnAvailableAppOnTheSameHostProfileAndPort
  Test: InstalledAppLinkTests.matchingChecksTheUrlBeforeLookingUpWhetherAnAppIsInstalled
  Test: InstalledAppLinkTests.theLongestMatchingPathWinsAndTiesBreakByName
  Test: InstalledAppLinkWindowTests.anOpenAppWindowComesForwardAndLoadsTheClickedLinkWithoutAskingAgain
  Test: InstalledAppLinkWindowTests.aPendingLinkStartsANewWindowAtTheClickedLinkEvenAfterTheAppClosed
  Test: InstalledAppLinkWindowTests.aStaleLauncherMessageLeavesAPendingLinkForTheNewLauncher
  Test: InstalledAppLinkWindowTests.aControllerOpenedDuringLaunchWaitStillLoadsTheClickedLink
- Only that plain left click qualifies → This time opens the page in the app for that click only without keeping it for the site or page, so the next click on the unchanged page asks again, Always keeps Allow or Don’t Allow per destination origin and profile, Ask forgets it, deny and block load the browser, and dismissing the question cancels the click; command, shift, option or control and middle clicks, private windows, links to the same site, sign-in links, new tabs or context-menu new tabs, AI-app profiles, Minis and installed-app windows stay in the browser without asking.
  Test: InstalledAppLinkTests.onlyAPlainLeftClickInABrowserTabToAnotherSiteIsEligible
  Test: InstalledAppLinkTests.thisTimeOpensOnlyOneOfTwoPendingLinks
  Test: InstalledAppLinkTests.thisTimeAppliesWithoutSiteMemoryAndAlwaysKeepsPerSiteAndProfile
  Test: InstalledAppLinkTests.denyStaysInTheBrowserWhileDismissingCancelsTheClick
  Test: InstalledAppLinkTests.theInstalledAppPermissionOffersAskAllowAndBlockOnly
  Test: InstalledAppLinkWindowTests.aPlainBrowserClickOpensAnInstalledAppAtTheClickedLink
  Test: InstalledAppLinkWindowTests.denyLoadsInTheBrowserAndDismissCancelsTheClick
  Test: InstalledAppLinkWindowTests.commandClickAndPrivateWindowLinksStayInTheBrowserWithoutAsking
  Test: InstalledAppLinkWindowTests.settingsOffKeepsTheLinkInTheBrowserWithoutAsking
  Test: InstalledAppLinkWindowTests.targetBlankAndContextMenuNewTabStayInTheBrowserWithoutAsking
- The installed app row in Site Controls and Settings › Privacy › Site Permissions → offers Ask, Allow and Block only, has no one-day option or Remember checkbox, is shared between both places, and changing it never cuts an open page.
  Test: InstalledAppLinkTests.siteControlsAndSettingsShareTheInstalledAppChoice

## Apps on This Mac
- Out of the box → off; no site can reach programs listening on this Mac.
  Test: LocalReceiversTests.theSiteDoorIsOffUntilItIsTurnedOn
- Turned on in Settings › Privacy → a site still needs its own switch in Site Controls; both must be on.
  Test: LocalReceiversTests.theSiteDoorNeedsBothSwitches
- The site's own switch turned on with its page open → the page loads again, since it gets its way to them only as it loads.
  Test: LocalAppPageTests.turningASiteOnLoadsItsPageAgain
- Turned off again → every site is shut out, whatever it was allowed. A connection or a call a page has open then, by that switch or the site's own, ends at once, and the page hears so.
  Test: LocalReceiversTests.theMasterSwitchShutsEverySiteDoor
  Test: LocalAppPageTests.turningASwitchOffEndsWhatIsOpen
- A link that turns out to be a download, or a load that's stopped → the page keeps its connections. They end when another page takes its place; back on one WebKit kept, the page hears they ended, so it can connect again.
  Test: LocalAppPageTests.onlyAPageThatLeavesLosesItsSocket
  Test: LocalAppPageTests.aPageComeBackToHearsItsSocketEnded
- An app slow to answer → has five minutes of silence, and an hour in all, unless the page stops waiting sooner; the call to the app then ends too.
  Test: LocalReceiversTests.aSlowAppHasMinutesToAnswer
  Test: LocalAppPageTests.aPageCanStopWaitingForAnApp
- A port browsers refuse (25, 587 and the like) → stays blocked, for sites and extensions.
  Test: LocalReceiversTests.aBlockedPortNeverLeaves
- A helper's answer past 32 MB, or with more than 64 KB of headers → refused while it arrives, so a helper that streams without end cannot fill memory.
  Test: LocalReceiversTests.aReplyThatNeverEndsIsCutOff
  Test: LocalReceiversTests.anAnswerWithHugeHeadersIsRefused

## Certificates
- Visit anyway on a public site's certificate warning → trusted until Zigzag quits, a day at most.
  Test: CertificateTrustTests.anExceptionRunsOut
- Visit anyway on a local server (this Mac, a .local name, a home network address) → kept across launches in Settings › Developer for that profile, per port, until its certificate changes or you remove it; never from a private window.
  Test: CertificateTrustTests.aLocalServersCertificateIsRemembered
- Visit anyway → opens the page's address exactly as it was, a %2B in it included.
  Test: CertificateTrustTests.certificateProceedKeepsTheAddressAsWritten
- A choice made in one profile → never read in another profile.
  Test: CertificateTrustTests.aRememberedChoiceIsTheProfilesOwn
- A profile deleted → the servers trusted in it are forgotten with it.
  Test: CertificateTrustTests.aDeletedProfileLeavesNoTrustedServer
- A choice kept before there were profiles → still the first profile's choice.
  Test: CertificateTrustTests.aChoiceKeptBeforeProfilesIsTheFirstProfiles
- A choice kept when choices were one list for every profile → every profile there was then keeps it, so nobody is asked again; a profile made later starts with none.
  Test: CertificateTrustTests.aChoiceKeptBeforeIsEveryExistingProfiles
- Developer Mode's local servers → only a page on this Mac by address (a loopback name or address, or a name that resolves only to this Mac, as a .test development name does) may have a local server's certificate accepted, even when a remote page's site is listed; anything else gets the warning.
  Test: LocalServerTrustTests.aListedSiteElsewhereNeverGetsALocalServersCertificate
  Test: LocalServerTrustTests.aDevelopmentNameOnThisMacIsTrustedAndAPublicOneIsNot
- A client certificate you always send → kept for the profile whose page chose it; another profile is asked again.
  Test: ClientCertificatesTests.aKeptCertificateBelongsToItsProfile
- A client certificate kept when choices were one list for every profile → every profile there was then keeps it; a profile made later starts with none.
  Test: ClientCertificatesTests.aChoiceKeptBeforeIsEveryExistingProfiles
- A site asks which certificate to use, and its page is stopped or goes elsewhere before you answer → the question goes, or never shows, and that isn't taken as a no. A page beside it waiting for the same answer then asks for itself.
  Test: ClientCertificatesTests.aPageWaitingAsksOnceTheOneThatAskedHasGone
  Test: ClientCertificatesTests.aPageGoneDuringTheSearchIsntAsked
- A site refuses the certificate it was sent, or won't open without one after Cancel, and its error page shows → Try Again asks which to use. The one you always send stays kept until you choose another. One that opened the site earlier this session is sent once more first, as the connection may only have dropped.
  Test: ClientCertificatesTests.tryAgainAsksAgain
  Test: ClientCertificatesTests.aCertificateThatOpenedTheSiteIsTriedOnceMore
- A site asks which certificate to use in a tab behind the one you're on, or while the window is minimized or Zigzag hidden → the page waits, and the question is there when you go to it.
  Test: ClientCertificatesTests.aPageOutOfSightKeepsItsQuestion
- Two tabs want the same certificate, one out of the other's sight → each asks for itself, and the one you choose goes for both. Closing the tab that asks isn't a no: one beside it then asks for itself.
  Test: ClientCertificatesTests.aTabLeftInFrontAsksForItself
  Test: ClientCertificatesTests.closingTheTabThatAsksLeavesTheOtherToAsk
- The question which certificate to use has just come up → Return, Continue and a double-click on a certificate do nothing in its first half second, and a Return held down never answers it. Cancel and Esc answer at once.
  Test: DialogPasswordFixesTests.aReturnMeantForThePageSendsNoCertificate

## User agent
- Nothing chosen for a site → its pages get Zigzag's own user agent, as before.
  Test: SiteUserAgentsTests.nothingChosenLeavesZigzagsOwn
- User agent in Site Controls and Settings › Privacy › Sites → one flat menu: Default, Safari, Safari (Latest), Chrome, Firefox, then Custom… to type one.
  Test: SiteUserAgentsTests.theChoicesAreDefaultSafariChromeFirefox
- Default → named with the Safari it sends, the installed one, like Default (Safari 27.3).
  Test: SiteUserAgentsTests.theChoicesAreDefaultSafariChromeFirefox
- Safari or Safari (Latest) sending exactly what Default sends → not offered, so nothing is listed twice; on an older Safari, Safari (Latest) stays.
  Test: SiteUserAgentsTests.theChoicesAreDefaultSafariChromeFirefox
- A site whose kept choice sends what Default sends → that choice is still listed, and shown as chosen.
  Test: SiteUserAgentsTests.aChoiceThatSendsWhatDefaultSendsStaysChosen
- Default in Settings › Privacy › Sites under a parent domain's choice → Zigzag's own, as from Site Controls.
  Test: SiteUserAgentsTests.defaultFromSettingsUnderAParentIsZigzagsOwn
- A choice for a site → its pages are sent that from their first load, in new tabs, Zigzag Mini and installed apps too; the open tab reloads with it.
  Test: SiteUserAgentsTests.aKeptChoiceIsSentFromTheFirstLoad
- A choice for a site → a page's new window or pop-up on it is sent that from its first request.
  Test: SiteUserAgentsTests.aNewWindowStartsWithTheSitesChoice
- A choice for a site → covers its subdomains; a subdomain's own choice wins, Safari included.
  Test: SiteUserAgentsTests.aSiteCoversItsSubdomainsAndTheMostSpecificWins
- Back to Default, or × in Settings › Privacy › Site Permissions → the site gets Zigzag's own again.
  Test: SiteUserAgentsTests.removalRestoresTheDefault
- A choice → kept across launches and listed in Settings › Privacy › Site Permissions.
  Test: SiteUserAgentsTests.choicesReadBack
- Custom… → the typed agent is trimmed to one line; an empty one, or one with characters a header can't carry, can't be used.
  Test: SiteUserAgentsTests.aTypedAgentIsTrimmedAndNeverEmpty
- Chrome and Firefox → named at a current version, one more every four weeks.
  Test: SiteUserAgentsTests.browserVersionsMoveOn
- Safari's version wherever Zigzag names one it isn't (Safari (Latest), Slack's, the iPhone and iPad presets) → worked out from the date, never typed: N.0 each September 15 from Safari 26 in 2025, then a point release every seven weeks; never lower than the installed Safari, compared as numbers (26.10 after 26.7); no network.
  Test: SiteUserAgentsTests.safariVersionsMoveOnWithItsReleases
- Site Controls in a private window → no User agent row; its pages follow a choice kept for the site.
  Test: SiteUserAgentsTests.privateWindowsFollowKeptChoicesWithoutTheRow
- addons.mozilla.org → still asked for as Firefox, whatever is chosen.
  Test: SiteUserAgentsTests.theAddonsStoreIsStillAskedForAsFirefox
- Slack, with the installed Safari more than one major behind the newest and nothing chosen → its pages are told the newest Safari; Site Controls' User agent names that version with a line saying why.
  Test: SiteUserAgentsTests.slackIsToldSafari26AtLeast
- User agent in Site Controls there → Recommended for Slack, Zigzag's Own, Safari, Safari (Latest), Chrome, Firefox, then Custom…; each is what Slack is then sent, Recommended being the newest Safari again. Every other site's menu is as before.
  Test: SiteUserAgentsTests.whatSlackIsSentIsShownAndReplaceable
  Test: SitePanelLayoutTests.theUserAgentRowSaysWhatSlackIsSent
- Settings › Privacy › Site Permissions → lists Slack's the same way, with the line and no ×; its menu changes it. × on a kept choice, Forget or Reset All… → Slack is told the newest Safari again.
  Test: SiteUserAgentsTests.settingsListsTheBuiltInAndChangesIt
- Zigzag's Own → kept across launches; a kept value this build doesn't know is dropped, never read as another choice.
  Test: SiteUserAgentsTests.zigzagsOwnOnSlackSurvivesRelaunch
  Test: SiteUserAgentsTests.unknownStoredValuesAreDropped
- Safari (Latest), right after Safari in User agent in Site Controls and Settings › Privacy › Sites → the site is told the newest Safari, or the installed one when that's newer; kept, synced and read back like the others, and a build that doesn't know it drops it.
  Test: SiteUserAgentsTests.theChoicesAreDefaultSafariChromeFirefox
  Test: SiteUserAgentsTests.choicesReadBack
  Test: SiteUserAgentsTests.unknownStoredValuesAreDropped
  Test: SitePanelLayoutTests.theUserAgentRowSaysWhatSlackIsSent
  Test: SiteUserAgentsTests.settingsListsTheBuiltInAndChangesIt
- A page that refuses Zigzag with an error status and says the browser is too old or not supported → a notice says so, with Site Controls to change the user agent; once per address. A bot check or an ad-block wall that refuses the page → no notice.
  Test: BrowserRefusalTests.aSiteSayingTheBrowserIsOldIsAnswered
  Test: BrowserRefusalTests.aRefusalAboutSomethingElseIsLeftAlone
- That notice about a page in a split → its Site Controls opens the panel for that page, whichever pane you're in, and that pane becomes the one you're in.
  Test: PaneSiteControlsTests.aPagesNoticeOpensItsOwnControls

## Third-party cookies
- Third-party cookies in Site Controls and Settings › Privacy › Sites → Default, Allow embedded sign-in or Block all. Default keeps tracking prevention on, blocking third-party cookies until you've used the site; after that WebKit's own list decides.
  Test: CrossSiteCookiesTests.perSiteChoicesBlockAndAllowRealFrameCookies
  Test: SiteControlTests.everyControlReadsWritesAndClearsFromBothSurfaces
- Allow embedded sign-in → logs the site's user interaction, so third-party frame HTTP and script cookies work on it, including in nested frames; other sites are unaffected.
  Test: CrossSiteCookiesTests.allowSignInLetsNestedFramesAndLeavesOtherSitesAlone
  Test: CrossSiteCookiesTests.embeddedSessionIsVisibleOnlyOnTheAllowedSite
- If WebKit cannot grant and revoke an exception, Zigzag keeps WebKit's default cookie policy and hides the choice in Site Controls. Existing settings can still be cleared.
  Test: CrossSiteCookiesTests.missingCookieExceptionAPIKeepsWebKitDefaults
- WebKit records an interaction for the registrable domain shared by sibling hosts. Removing the last sign-in exception for a domain clears its tracking record. Other domains keep their existing records, including those without explicit site choices.
  Test: CrossSiteCookiesTests.revokingOnlyTheLastSiblingClearsTheDomain
  Test: CrossSiteCookiesTests.resetClearsOnlyAllowedDomains
  Test: CrossSiteCookiesTests.clearingOneDomainPreservesUnrelatedWebKitStatistics
- Block all → blocks third-party HTTP and script cookies under the site even after you've used it and for sites WebKit never classified as trackers; first-party and same-site cookies still work, a more-specific Allow under it still works, and a stricter Block site below that Allow still blocks.
  Test: CrossSiteCookiesTests.perSiteChoicesBlockAndAllowRealFrameCookies
  Test: CrossSiteCookiesTests.moreSpecificAllowBeneathStrictParentWorks
  Test: CrossSiteCookiesTests.strictRulesCarryAllowExceptionsAndScriptReadsPolicies
- A trailing dot on a DNS name keeps the same cookie choice. Hosts with underscores follow the same rules as other sites, including more specific exceptions.
  Test: CrossSiteCookiesTests.cookieRulesUseTheSameHostSpellingAsSiteControls
- If WebKit cannot prepare a cookie rule, Zigzag stops loads that need the missing change and retries on the next navigation. Existing rules keep working for other sites.
  Test: CrossSiteCookiesTests.failedCookieRulesKeepWorkingSitesAndRetryOnNavigation
  Test: CrossSiteCookiesTests.aFailedReplacementKeepsTheLastWorkingRules
- Choices → kept per profile and carried by backups, never by iCloud sync; changing or removing one, Forget or Reset All… reloads the affected open tabs after what was queued for the site is applied, never private tabs or other profiles; private windows keep no choices and leave their own store untouched.
  Test: CrossSiteCookiesTests.choicesAreKeptPerProfileAndCoverSubdomains
  Test: CrossSiteCookiesTests.backupCarriesThirdPartyCookieChoicesAndSyncDoesNot
  Test: SiteControlTests.settingsWritesReachTheOpenTabsOfTheSite
  Test: SiteControlTests.resettingAllThirdPartyCookieChoicesReloadsOpenTabs
  Test: SiteControlTests.reloadWaitsForQueuedEffectsAndSkipsOtherProfiles
  Test: CrossSiteCookiesTests.privatePagesDetachRulesAndScript
  Test: CrossSiteCookiesTests.settingsReachMinisAndInstalledApps
- A pop-up outlives its opener → it still picks up that profile's cookie rules on subsequent loads. A failed change stops affected loads as in a tab. Private windows and other profiles are unchanged.
  Test: CrossSiteCookiesTests.openControllersFollowTheirProfileAfterTheOpenerCloses
  Test: CrossSiteCookiesTests.failedCookieRulesKeepWorkingSitesAndRetryOnNavigation
- Settings › Privacy › Sites → lists each choice with the same names, values and writes as Site Controls.
  Test: SiteControlTests.settingsRowsShareNamesValuesAndWrites
- Site Controls' More for This Site → the Third-party cookies row changes the choice at once and reloads the page.
  Test: SitePanelRowsTests.everydaySwitchesFirstAndTheRestOnMore
  Test: SitePanelLayoutTests.choosingThirdPartyCookiesInSiteControlsReloadsThePage
- A private window → no Third-party cookies row, and nothing kept or cleared for the site.
  Test: SiteControlTests.privateWindowsKeepAndClearNothing
  Test: CrossSiteCookiesTests.privatePagesDetachRulesAndScript
- Ask About Cookies… at the foot of the Site Controls row's menu → opens a card with Not now first and Allow embedded sign-in last; Allow embedded sign-in or Block all keeps the same per-site choice and shows a toast naming Site Controls; Not now changes nothing, no Remember box is offered, and private windows ask nothing. The rows remain the way to change or clear it, and no prompt opens on its own when cookies are blocked.
  Test: SiteCookiePromptTests.promptOffersChoicesWithoutRemember
  Test: SiteCookiePromptTests.promptAnswerMapsToPersistentChoice
  Test: SiteCookiePromptTests.promptAllowWritesChoiceReloadsAndToasts
  Test: SiteCookiePromptTests.promptCancelLeavesChoiceUnchangedAndNoToast
  Test: SiteCookiePromptTests.promptPrivateWindowDoesNotAskOrWrite
  Test: SiteCookiePromptTests.promptBlockAllRevokesAllowAndRowsStillClear
  Test: SitePanelLayoutTests.promptActionOpensQuestionWithoutChangingChoice

## Compatibility mode
- Compatibility mode on for a site in Site Controls → extensions, ad blocking, cookie banners, zapped elements and custom style are all off there and on its subdomains; other sites keep theirs.
  Test: SiteCompatibilityTests.onSetsEverythingAsideForThatSiteOnly
- A page without ad blocking (Compatibility mode, or Ad blocking off for its site) that opens another site in a new tab, or downloads a file from one → stays without it, before and after a reload; the new tab follows its own site.
  Test: ContentBlockerTests.aTabAPageOpensLeavesThePagesOwnBlocking
  Test: PageDownloadsTests.anotherSitesFileLeavesThePagesOwnBlocking
- An address on such a site that sends you on to another (google.com/url, a sign-in) → the page follows the site it lands on, in the same tab or a new one; leaving a page with changes still asks once, and a file you clicked for is still your click's.
  Test: ContentBlockerTests.aPageSentOnFollowsTheSiteItLandsOn
  Test: LeavePageTests.aLinkSentOnAsksOnce
  Test: PageDownloadsTests.aFileSentOnIsStillTheClicks
- Sent on by Back, Forward or Reload, or in a window that still has the page that opened it (a sign-in window, which talks to it) → the page it lands on goes without ad blocking until it's next loaded, and the two pages stay connected.
  Test: ContentBlockerTests.aWindowSentOnKeepsThePageThatOpenedIt
- A pop-up window → without ad blocking where its own site has it off, as in a tab, and where the page that opened it, in a tab or another pop-up, goes without.
  Test: ContentBlockerTests.aPopUpWindowFollowsItsSiteAndItsOpener
  Test: ContentBlockerTests.aPopUpsOwnPopUpGoesWithoutAsItDoes
- Turned off again → the site's own choices for each come back exactly as they were; none of them changed while it was on.
  Test: SiteCompatibilityTests.offRestoresTheChoicesExactly
- Turned off on a subdomain of a site it's on for → off for that site too, as allowing ads is.
  Test: SiteCompatibilityTests.offOnASubdomainTakesTheCoveringSiteOff
- While it's on → Ad blocking, Cookie banners and Extensions show off and dimmed, saying it's compatibility mode; the zapped and Custom style rows say Off.
  Test: SiteCompatibilityTests.overriddenRowsShowOffAndDimmed
- While it's on → Site Controls by the address is in the accent, and says so in its tooltip and to VoiceOver.
  Test: SiteCompatibilityTests.siteControlsShowsItInTheAccent
- Turning it on or off → the page reloads once.
  No test yet.
- Turned on → kept across launches and listed in Settings › Privacy › Site Permissions, where × and Forget turn it off.
  Test: SiteCompatibilityTests.itIsKeptAndListedInSettings
- A private window → follows it with no row of its own, and keeps nothing new for the site.
  Test: SiteCompatibilityTests.privateWindowsFollowItAndKeepNothing
- Boosts saved before it existed → still load, with it off.
  Test: SiteCompatibilityTests.boostsSavedBeforeCompatibilityStillRead

## One-day grants
- Camera, microphone, location, notifications and screen sharing questions → Remember is replaced by the duration dropdown: This time, For One Day or Always on this site. It starts at Always on this site for notifications, camera, microphone and location, and This time for screen sharing; private windows and places the site can't remember show only This time. Other questions that keep an answer (downloads, pop-ups and the rest) keep the Remember checkbox; it starts unchecked for downloads and pop-ups. AI Apps/headless profile pages ignore kept and one-day answers and store no one-day grant.
  Test: PermissionPromptTests.aScopeQuestionOffersThisTimeOneDayAndAlways
  Test: PermissionPromptTests.aScopeDropdownIsVisibleWithDefaultAndHidesRemember
  Test: PermissionPromptTests.aPrivatePromptShowsNoScopeAndKeepsThisTime
  Test: PermissionPromptTests.aHeadlessPromptRecheckIgnoresTemporaryGrant
  Test: ScreenSharingPromptTests.aHeadlessScreenRequestIgnoresTemporaryGrant
  Test: PermissionPromptTests.aUnsupportedPromptKeepsRemember
  Test: PermissionPromptTests.chromeKeptQuestionsStartWithRememberChecked
- Prompt edge cases → a scoped cancel answers nothing; an unsupported prompt's early/in-flight Remember answer keeps `.site` when rememberable; an active temporary grant rechecked or returned in flight stays `.oneDay`/not remembered (never promoted to `.site`); a screen request that cannot remember clamps to `.page`; a duplicate/recheck answer preserves the existing active expiry; an AI Apps/headless profile ignores temporary grants like kept answers in prompt recheck/in-flight and screen requests and stores none.
  Test: PermissionPromptTests.aScopedCancelAnswersNothing
  Test: PermissionPromptTests.aUnsupportedEarlyAndInFlightRememberPreservesSite
  Test: PermissionPromptTests.aRecheckAndInFlightTemporaryAnswerStaysOneDay
  Test: PermissionPromptTests.aHeadlessPromptRecheckIgnoresTemporaryGrant
  Test: ScreenSharingPromptTests.aUnrememberableScreenRequestClampsToPageOnly
  Test: ScreenSharingPromptTests.aHeadlessScreenRequestIgnoresTemporaryGrant
  Test: SitePermissionsPolicyTests.aDuplicateOneDayAnswerPreservesExpiry
  Test: SitePermissionsPolicyTests.aPermanentHelpersIgnoreTemporaryGrant
  Test: SitePermissionsPolicyTests.aHeadlessProfileDoesNotReadTemporaryGrant
- AI Apps/headless profile → never reads a one-day grant, like kept answers (`kept`/`getsYourData`): prompt recheck/in-flight and screen requests ignore it, decisions/rows ignore it, no temp grant is stored for that profile, and its pages are asked as before.
  Test: SitePermissionsPolicyTests.aHeadlessProfileDoesNotReadTemporaryGrant
  Test: PermissionPromptTests.aHeadlessPromptRecheckIgnoresTemporaryGrant
  Test: ScreenSharingPromptTests.aHeadlessScreenRequestIgnoresTemporaryGrant
- Embedded-frame one-day grants in host rows → an active temporary grant stored only under a `page|embed:frame|subject` key still shows on its host site's Site Controls and Settings rows as For One Day with the earliest expiry and Revoke One-Day Grant; the summary/choice counts it allowed. Revoke, Ask, Forget or Reset removes every site and embedded temporary key for that permission, preserving each key's own expiry and action when For One Day is re-selected; expiry/revoke emits `temporaryEnded` once per removed key whose exact key has no permanent answer remaining. Embedded-key signals carry the embedded origin and clear only that frame's page-only answer without cutting host or embedded active use.
  Test: SitePermissionsPolicyTests.aEmbeddedTempGrantShowsInHostRowAndRevokes
  Test: SitePermissionsPolicyTests.aTemporaryEndedPerRemovedKeyUsesExactPermanentCheck
  Test: SitePanelLayoutTests.aEmbeddedTempGrantShowsInHostRowAndRevokes
  Test: SettingsSitePermissionsTests.aEmbeddedTempGrantShowsInHostRowAndRevokes
  Test: LiveBlockTests.aOneDayEmbeddedGrantRevokeClearsOnlyItsPageAnswerWithoutCuttingThePage
- For One Day → the permission is allowed for 24 hours from the grant, then the site asks again; it is never stored as a permanent Allow. Rechecking or re-selecting For One Day while the grant is active keeps its original expiry.
  Test: SitePermissionsPolicyTests.aOneDayGrantAllowsForTwentyFourHoursThenAsks
  Test: SitePermissionsPolicyTests.aDuplicateOneDayAnswerPreservesExpiry
- For One Day with Don’t Allow → that answer holds for the page only; no temporary deny is kept and the site asks again next visit.
  Test: PermissionPromptTests.aOneDayDenyIsPageOnly
  Test: SitePermissionsPolicyTests.aOneDayDenyStoresNoTemporaryGrant
- Precedence → a kept Allow or Block wins over a one-day grant; an active one-day grant wins over a page-only answer; then Ask. A prompt never overrides a kept answer; choosing For One Day explicitly in Site Controls or Settings replaces a kept Block or Allow and writes the one-day grant.
  Test: SitePermissionsPolicyTests.aOneDayGrantNeverOverridesAKepBlockOrPromotesToPermanentAllow
  Test: SitePermissionsPolicyTests.aKnownAnswerSiteWinsOverTemporaryAndPage
  Test: PermissionPromptTests.aKnownTemporaryAnswerKeepsItsScope
  Test: SiteControlsPermissionTests.aExplicitOneDayRowReplacesAKeptBlockWhilePromptRefuses
- A one-day grant expires at exactly 24 hours → it is removed and the site asks again.
  Test: SitePermissionsPolicyTests.aOneDayGrantExpiresAtTheBoundaryAndPurges
- A one-day grant is per profile and per origin (scheme, host and port).
  Test: SitePermissionsPolicyTests.aOneDayGrantIsPerProfileAndPerOrigin
- A private window → no one-day option, prompt scope or storage; it follows a one-day grant already kept for the profile like other kept answers, showing it in private Site Controls rows as effective Allow with the single localized expiry status `Allowed until …` until it lapses (never Ask while the expiry says allowed), with no `For One Day` option, no `Revoke One-Day Grant` action, and read-only while that temp is active; private UI cannot write or revoke a one-day grant.
  Test: SitePermissionsPolicyTests.aPrivateWindowKeepsNoOneDayGrant
  Test: SiteControlsPermissionTests.aPrivateWindowOffersNoOneDayChoice
  Test: SiteControlsPermissionTests.aPrivateWindowCannotWriteTemp
  Test: SiteControlsPermissionTests.aPrivateRowFollowsProfileTempUntilExpiry
  Test: SitePanelLayoutTests.aPrivateWindowRowFollowsProfileTempUntilExpiry
- Screen sharing for one day → keeps the chosen Share Screen… or Share Window… action; Site Controls' For One Day uses Share Window….
  Test: SitePermissionsPolicyTests.aOneDayScreenGrantKeepsItsAction
  Test: ScreenSharingPromptTests.aOneDayScreenRequestPathKeepsScopeAndAction
- A one-day grant expires or is revoked while the site's page is open → camera and microphone end, location watches end, notifications go and the page reads Ask; the permission's page-only answers are cleared. Screen sharing stops applying to new requests, while a share already running stays until stopped (WebKit has no API to end it). Each removed temporary key signals `temporaryEnded` only when that exact key has no permanent answer remaining. A one-day grant for an embedded frame clears only that embedded frame's page-only answer on its host page; the host page's own capture, location and notifications continue, and the embedded frame's own active capture, location and notifications use also continues after expiry (no live cut for embedded keys; its next request asks again or follows a kept answer).
  Test: LiveBlockTests.aOneDayGrantExpiryCutsTheCamera
  Test: LiveBlockTests.aOneDayGrantExpiryCutsTheMicrophone
  Test: LiveBlockTests.aOneDayGrantExpiryEndsNotifications
  Test: LocationBlockTests.aOneDayGrantExpiryEndsALocationWatch
  Test: LivePermissionsTests.aOneDayGrantExpiryForScreenDoesNotCutLive
  Test: LiveBlockTests.aOneDayEmbeddedGrantExpiryClearsOnlyItsPageAnswerWithoutCuttingThePage
- A web notification needs a current grant through system authorization, icon loading and delivery. Private tabs cannot send one. A late response for a replaced notification leaves its replacement alone.
  Test: WebNotificationsTests.aGrantMustStillBeCurrentWhenTheNotificationArrives
  Test: WebNotificationsTests.aReplacedNotificationCannotClearItsSuccessor
  Test: WebNotificationsTests.aPrivateTabNeverStartsNotificationDelivery
- Ending a site's notification grant withdraws its notifications in that profile even after its last tab closes. Granting access again does not resume a revoked request.
  Test: WebNotificationsTests.expiryWithdrawsNotificationsEvenAfterTheLastPageCloses
  Test: WebNotificationsTests.aNewGrantDoesNotReviveARevokedNotification
- Expiry timing → a main-run-loop timer is set to the earliest active expiry across all profiles and is rescheduled after every one-day set, revoke, expiry or clear; waking from sleep or a system clock change expires due grants and reschedules, and reads never honor an expired grant, so active-use cuts are not delayed by an older later timer.
  Test: SitePermissionsPolicyTests.aTemporaryExpiryUsesEarliestGrantAcrossProfiles
  Test: SitePermissionsPolicyTests.editingAnotherGrantExpiresTheOneAlreadyDue
  Test: SitePermissionsPolicyTests.revokingADueGrantBeforeItsTimerFiresEndsCaptureOnce
  Test: SitePermissionsPolicyTests.aTemporaryExpiryWakeOrClockChangeExpiresAndReschedules
- A one-day grant is kept in Site Controls and Settings › Privacy › Site Permissions with its single localized expiry status/detail `Allowed until …` (the dropdown supplies `For One Day`; no composed `For One Day (…)` fragments); host rows cover site and embedded temporary grants, show the earliest expiry, and public rows offer `Revoke One-Day Grant`; Ask, Revoke One-Day Grant, Forget or Reset All… ends every temporary key for the permission on that site, embedded keys included. Open Site Controls/Settings refresh on expiry without reopening: a row returns to Ask (or the kept answer) only when `noteAsked`/another kept choice exists, otherwise a temp-only row/site disappears; a Settings row changed there stays Ask until Settings closes.
  Test: SitePanelLayoutTests.aOneDayGrantShowsExpiryAndRevokesToAsk
  Test: SitePanelLayoutTests.aEmbeddedTempGrantShowsInHostRowAndRevokes
  Test: SitePanelLayoutTests.aOneDayGrantExpiryRemovesRowWhenNotAsked
  Test: SitePanelLayoutTests.aOneDayGrantExpiryRefreshesOpenPanelToAskWhenAsked
  Test: SettingsSitePermissionsTests.listsOneDayGrantWithExpiry
  Test: SettingsSitePermissionsTests.aOneDayGrantRevokeActionEndsIt
  Test: SettingsSitePermissionsTests.aEmbeddedTempGrantShowsInHostRowAndRevokes
  Test: SettingsSitePermissionsTests.aOneDayGrantExpiryRemovesSiteFromOpenSettings
  Test: SettingsSitePermissionsTests.aOneDayGrantExpiryRefreshesOpenSettingsRowWhenAnotherChoiceExists
  Test: SettingsSitePermissionsTests.aOneDayGrantExpiryRefreshesChangedRowToAsk
- A one-day grant is carried in a backup and not synced with iCloud; whole-second and fractional expiry epochs round-trip through backup apply, malformed entries are ignored and pruned, and older builds ignore the store and never read it as a permanent Allow.
  Test: SitePermissionsPolicyTests.aOneDayGrantIsBackedUpAndLeavesExistingStoresReadable
  Test: SitePermissionsPolicyTests.aOneDayGrantBackupRoundTripKeepsIntegerAndFractionalEpochs
- Restoring a backup that removes a one-day grant → live access ends as it does on revoke. Grants kept by the backup or in another profile continue.
  Test: SitePermissionsPolicyTests.restoringPermissionsEndsOnlyTheGrantsThatWereRemoved
- Pop-ups, downloads, open apps, installed app links, WebRTC, Apps on This Mac, download-rule handoffs and AI app uploads → no one-day option; their answers and Remember checkbox are unchanged, and `rememberTemporary`/`rememberAnswer` ignore unsupported permission kinds for one-day (no temporary grant written).
  Test: SiteControlsPermissionTests.oneDayIsOfferedOnlyForSupportedPermissions
  Test: SitePermissionsPolicyTests.aOneDayGrantIsIgnoredForUnsupportedPermissions
