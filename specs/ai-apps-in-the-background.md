# AI apps in the background

Settings › Automation › AI apps can use › Their Own Window, in the Background (#214; it was the Run AI apps in the
background switch until #607). Not chosen until you choose it, and only while Let AI apps use Zigzag is on too. AI apps
then work in an unseen window of their own, on the AI Apps profile.

## Turning it on
- Let AI apps use Zigzag on and their own window chosen → AI apps work in the background; either not → they don't.
  Test: HeadlessTests.onlyWithBothSwitchesOn
- The old switch → off is All Your Tabs, on is Their Own Window; AI apps turned on for the first time start on Only Tabs You Give Them.
  Test: AIAppsUseTests.migratesTheSetting
- `--headless` with either switch off → Zigzag says why on stderr and exits; a running copy ignores the request.
  Test: HeadlessTests.notAskedForWhileOff
- `--headless` with both on and Zigzag closed → no Dock icon or window; your windows wait until you open Zigzag.
  Test: HeadlessTests.yourWindowsWait
- Running for AI apps alone, open a link, a file, an installed site or a page handed off from another device → Zigzag is yours again, with its Dock icon and menus, and no longer quits by itself.
  Test: HeadlessTests.aHandedOffPageOrAFileMakesItYours
- Running for AI apps alone, nothing asked for 30 minutes and nothing downloading → Zigzag quits.
  Test: HeadlessTests.goesAfterAWhileWithNothingToDo

## Their window
- An app opens a tab → it's in their window, parked out of sight, on the AI Apps space.
  Test: HeadlessTests.theirWindow
- Their window → shows and keeps tabs only in the AI Apps spaces.
  Test: HeadlessWindowSpacesTests.itKeepsToItsProfilesSpaces
- Show AI Apps Window → their window comes on screen with the same tabs; closing it hides it again.
  Test: ShowHeadlessWindowTests.outAndBackWithTheSameTabs
- Their window on screen → its close button says Hide, File › Close Window is Hide AI Apps Window, and the toast has Hide; their tabs stay.
  Test: AgentSpaceTests.closingItHidesItAndSaysSo
- A page there asks for a dialog, a file, a sign-in or a permission → answered no at once, and the app is told.
  Test: UnattendedPageTests.aPermissionAskedThereIsRefusedAndTold
- A page there would send a form again (a reload, Back, a tab woken) → it isn't sent, and the app is told.
  Test: UnattendedPageTests.aFormIsNotSentAgainThere
- A page there asks for full screen → it fills its page only, never your screen.
  Test: NothingOfYoursTests.noFullScreenOrClipboardWrites
- A page there copies, cuts or writes the clipboard → refused.
  Test: NothingOfYoursTests.noFullScreenOrClipboardWrites
- A download there → into a Downloads folder in the AI Apps profile's data, out of your list and the Dock.
  Test: HeadlessTests.theirDownloadsHaveAFolderOfTheirOwn

## Your windows
- The AI Apps space → not in your sidebar (but for its key, below), command bar, space menus, Settings › Spaces or a space's Profile menu.
  Test: HeadlessWindowSpacesTests.yourWindowsLeaveTheirSpaceOut
- Edit Space in their window → its name, icon and colors change as any space's do; Profile reads AI Apps and can't be changed.
  Test: SpaceEditorTests.theAIAppsSpaceStaysOnItsProfile
- AI apps working in the background → a key with AI apps' pointer glyph (#631; it was sparkles) for the AI Apps space at the end of your space switcher, never in a private window; choosing it shows their window in your window's place.
  Test: AgentSpaceTests.itsInYourSwitcherOnlyWhileAIAppsWorkInTheBackground
- Swiping past your last space, while that key is there → their window, in your window's place; your window stays on its space.
  Test: AgentSpaceTests.swipingPastYourLastSpaceGoesThere

## Nothing of yours
- Saved sign-ins → never given to their pages.
  Test: NothingOfYoursTests.noSavedSignIn
- Client certificates → never given; the site goes on without one.
  Test: NothingOfYoursTests.noCertificate
- Passwords and My Card → never saved or filled there.
  Test: NothingOfYoursTests.noPasswordsOrCard
- Passkeys → their pages are told there are none.
  Test: NothingOfYoursTests.noPasskeys
- What you allowed a site → not given there; the site is asked, and so refused.
  Test: NothingOfYoursTests.noPermissionsYouGave
  Test: WebRTCChoiceTests.aiAppsDontReadKeptAnswers
- Your download and link rules → none apply there.
  Test: NothingOfYoursTests.noRulesOfYours
- Your site routes → none send their pages out.
  Test: NothingOfYoursTests.noRoutesOfYours
- Apps on This Mac → never reached from their pages.
  Test: NothingOfYoursTests.noDoorToAppsOnThisMac
- Your Archive → their tabs never go there.
  Test: NothingOfYoursTests.noPlaceInYourArchive

## Your sign-in, when you allow it (#607)
- In the background → an app can ask for your sign-in to one site with request_sign_in; with any other choice the tool isn't listed.
  Test: AIAppsUseTests.eachChoiceListsItsTools
- An app asks → Zigzag's own card in your front window names the app and the site, says what's copied and from which of your profiles (a menu when more than one has it), and quotes the app's reason on a line of its own; with no window of yours, or Zigzag not in front, a notification only brings up the card.
  Test: SignInGrantTests.allowWaitsASecond
  Test: SignInGrantTests.oneProfileHasNoFromRow
- Allow → never the default: Return does nothing, Escape is Don't Allow, and Allow takes no click for its first second.
  Test: SignInGrantTests.allowWaitsASecond
- Escape while the command bar, What's New or a menu is in front of the card, or a word is being composed → theirs; the next Escape is Don't Allow.
  Test: SignInGrantTests.escapeGoesToTheCommandBarFirst
- The sidebar or the window changes, or another profile is picked → the card stays in the middle of the page, inside it, and as tall as its text.
  Test: SignInGrantTests.theCardStaysOnThePage
- Allow → only that site's cookies, with its subdomains', are copied from the chosen profile into the AI Apps profile, as they are; never passwords, passkeys, certificates, storage or other sites.
  Test: SignInGrantTests.copiesOnlyThatSite
- A public suffix, an IP address, localhost, a non-web address or Zigzag's own pages → refused, with no card.
  Test: SignInGrantTests.refusedWithoutACard
- One app asks again while its card is up → the same card; for another site → refused until you answer.
  Test: SignInGrantTests.onePendingCard
- The same ask again while Zigzag looks through your profiles → still one card, both asks waiting on it.
  Test: SignInGrantTests.theSameAskTwiceIsOneCard
- Don't Allow, Reset Key, the app gone or AI apps off while Allow is still copying → Don't Allow: what was copied is removed, nothing is listed and no toast shows; a second Allow meanwhile does nothing.
  Test: SignInGrantTests.dontAllowDuringTheCopyWins
- Don't Allow → that app can't ask for that site again for 10 minutes; more than 3 asks a minute → refused.
  Test: SignInGrantTests.cooldownAfterDontAllow
  Test: SignInGrantTests.rateLimited
- Google, Apple, Microsoft or Facebook → one more line saying what else that sign-in opens.
  Test: SignInGrantTests.theAppsWordsStayOnOneLine
- Google's country sites (google.de, google.co.uk, google.com.au) → the same line as google.com.
  Test: SignInGrantTests.googlesCountrySitesWarnToo
- The tool's answers and what Settings keeps → never a cookie's name or value; the answer says how many.
  Test: SignInGrantTests.noValuesAnywhere
- Settings › Automation › Sign-ins You Gave AI Apps → each site, from which profile and when, with Take Back, which removes the site's cookies and website data from the AI Apps profile; deleting the profile forgets them all.
  Test: SignInGrantTests.takeBackRemovesTheSitesCookies
- Take Back → the site's open tabs on the AI Apps profile load again, signed out, in the AI Apps window and in your windows alike.
  Test: SignInGrantTests.takeBackFindsAppTabsInYourWindows
  Test: SignInGrantTests.takeBackReloadsTheirWindowsTabs
- Take Back while one of those tabs sleeps → it wakes signed out too, without the sessionStorage it held.
  Test: SignInGrantTests.takeBackForgetsWhatASleepingTabKept

## The profile
- Settings › Profiles → AI Apps is listed; its name can't be changed.
  Test: HeadlessProfileTests.itsNameStays
- Delete it while AI apps work in it → refused.
  Test: HeadlessProfileTests.itsNotRemovedWhileAIAppsUseIt
  Test: GivenTabsTests.theirProfileStaysWhileAnAppsTabIsOpen
- Delete it → its space and routes to it go too; it's made anew when next needed.
  Test: HeadlessSpaceTests.madeOnceAndGoneWithItsProfile
