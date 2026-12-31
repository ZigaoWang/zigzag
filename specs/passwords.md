# Passwords

## The fill menu
- Click a sign-in field, its placeholder or the box around it → Zigzag's menu opens under it; a click elsewhere that the page answers by moving the cursor there doesn't open it.
  Test: PasswordMenuTests.aClickOnAPlaceholderOverTheFieldOpensTheMenu
- A field scrolled away or off the page → no menu, and nothing is filled into it.
  Test: PasswordMenuTests.aFieldOffThePageYouSeeGetsNoMenu
- A field in Zigzag Mini or an installed app's window → the same menu as in a browser window, over that window's page.
  Test: PasswordMenuTests.aFieldInAnInstalledAppGetsTheMenu
- A private pop-up stays open while its tab moves to another profile → the pop-up keeps the original profile's password manager and passkey settings.
  Test: LiveBlockTests.aPrivatePopupKeepsItsPasswordProfileWhenItsOpenerMoves
- A field in a site's pop-up window, like Sign in with… → the same menu as in a tab, over the pop-up's page, and the key icon where tabs have it. A private window's pop-up is private, one of an AI app's own pages gets nothing, and neither does an extension's own page in a pop-up.
  Test: PasswordMenuTests.aFieldInAPopUpGetsTheMenu
  Test: PasswordMenuTests.aPrivateWindowsPopUpIsPrivate
  Test: NothingOfYoursTests.noPasswordsInAPopUp
- A sign-in field inside a frame → no menu; only the page's own fields get one.
  No test yet.
- What it offers → logins saved for this exact address, newest used first, then one row for other parts of the site, which lists them once you pick it; Passwords… is always last, alone when nothing is saved.
  Test: SystemPasswordsTests.passwordsComesLastOnEverySignIn
  Test: PasswordMenuTests.theOtherPartsOfTheSiteEndWithPasswords
- The arrow keys in it → VoiceOver says the row they reach.
  Test: PasswordMenuTests.theArrowKeysSayWhichRowTheyreOn
- A field for your own name on a sign-up form (first, last or full name) → offers My Card, not your logins, and has no key icon.
  Test: PasswordSafetyTests.yourNameOnASignUpFormIsntASignInField
- A new-password field → Use Strong Password first, then your logins; in a private window a note takes its place.
  Test: PasswordMenuTests.aNewPasswordFieldOffersAStrongOneAndYourLogins
- Start scrolling over the page or the menu → it goes at once; the glide of an earlier scroll leaves it, and so does a box on the page that scrolls by itself.
  Test: SystemPasswordsTests.aScrollHidesTheMenuAsItStarts
  Test: PasswordMenuTests.aBoxThatScrollsByItselfLeavesTheMenu
- Click a sign-in field in another window, or the other page of a split, while the menu is up → the menu moves there, and the first page has its arrow keys, Return and Esc back.
  Test: PasswordMenuTests.theMenuMovingToAnotherWindowGivesTheFirstPageItsKeysBack
- Switch tabs → the menu goes, and the Mac's list with it.
  No test yet.
- Another page arrives in its tab → the menu goes; one arriving in another tab, or in another window, leaves it open.
  Test: PasswordMenuTests.aPageArrivingBehindLeavesTheMenuOpen
- Zoom the page, resize the window or pane, or the page moves the field → the menu stays under the field, never over it.
  Test: PasswordMenuTests.theMenuFollowsAFieldThatMoves
- A pinched-in page → the menu opens under the field.
  Test: PasswordMenuTests.aPinchedPageStillPutsTheMenuUnderItsField

## Filling
- Pick a login → the username and password go into the fields you can see, under any placeholder; a field covered by something else stays empty.
  Test: PasswordMenuTests.aPasswordFillsUnderItsPlaceholder
- Pick Fill from My Card → fills the fields of that form your card has something for; a username, nickname or middle name is left to you, and a Chinese, Japanese or Korean name goes in family name first.
  Test: PasswordSafetyTests.myCardLeavesUsernamesToYou
  Test: PasswordSafetyTests.yourNameIsInItsLanguagesOrder
- The page went to another site before the fill → nothing is filled, and a note says the page changed.
  Test: PasswordMenuTests.aPageThatMovedOnSaysSo
- A fill that didn't happen, a strong password saved or not → a note over the page, in a browser window, Zigzag Mini, an installed app or a pop-up.
  Test: PasswordMenuTests.whatAFillHasToSayShowsInZigzagMiniAndInstalledApps
  Test: PasswordMenuTests.whatAFillHasToSayShowsInAPopUp

## Passwords… (the Mac's list)
- Passwords… → the Mac's own AutoFill list, opened on the field the menu was for.
  Test: SystemPasswordsTests.thePanelIsAskedForOnTheFieldTheMenuWasFor
- What you pick there → fills only the site it was asked for, in the tab in front, and is never offered for saving.
  Test: SystemPasswordsTests.onlyTheSiteItWasAskedForGetsIt
- Scroll the page → the list closes; the glide of an earlier scroll leaves it.
  Test: SystemPasswordsTests.theListClosesWhenThePageScrolls
- Go to another page, or the page changes its address → the list closes.
  Test: SystemPasswordsTests.theListClosesWhenThePageGoesElsewhere
- Move, resize, minimize or close the window → the list closes.
  Test: SystemPasswordsTests.theListClosesWhenTheWindowMovesOrResizes
- macOS 27's key icon → in sign-in fields only while Zigzag fills passwords and no password manager extension is on; a click opens the Mac's list.
  Test: SystemPasswordsTests.theKeyIconIsOnlyZigzagsWhenItFills
- The hidden field Zigzag lays over the page for the list → shows nothing, keeps nothing, and gives its text to no copy, drag, service or screen reader.
  Test: SystemPasswordsTests.thePasswordViewGivesItsTextToNothing

## Saving
- Sign in with a password you typed → once the site takes it, Save password? (or Update password?) at the top of the page; a wrong one, the form back empty, is never offered.
  Test: DialogPasswordFixesTests.failedSignInIsDropped
- A sign-in that ends on another site (login.example.com, then the app's own) → the question stays there too, also as that page changes its own address, and goes once the tab goes on to a third site.
  Test: PasswordMenuTests.aSignInThatLandsOnAnotherSiteKeepsItsQuestion
- Sign in on a site's pop-up window → once the site takes it, or the pop-up closes itself, the same question comes up as the pop-up closes, over the page that opened it, and stays while that page is on its own site.
  Test: PasswordMenuTests.aSignInPopUpThatClosesItselfOffersToSave
  Test: PasswordMenuTests.aPopUpYouCloseOnceSignedInOffersToSave
- A pop-up no tab opened, or whose tab has closed → the question comes up over the front tab of the window it came from, past any pop-up between.
  Test: PasswordMenuTests.aPopUpWithNoOpenTabAsksOverTheWindowItCameFrom
- A pop-up closed by you, or by a Cancel in it or in the page that opened it, before the site answered → nothing is offered.
  Test: PasswordMenuTests.aPopUpClosedBeforeTheSiteAnswersOffersNothing
  Test: PasswordMenuTests.aCancelThatLeadsToAnotherPageOffersNothing
  Test: PasswordMenuTests.aPopUpThatClosesAtThePressTookNothing
- Type a password and press Cancel, Forgot password? or a link to another page → it wasn't sent, or was turned down, so nothing is offered.
  Test: PasswordMenuTests.aCancelThatLeadsToAnotherPageOffersNothing
  Test: PasswordMenuTests.aPopUpsOwnCancelSendsNothing
  Test: PasswordMenuTests.aStrongPasswordCanceledInAPopUpStaysPending
- A sign-in turned down for a mistyped name, put right with the password still in its field → the question has the right name.
  Test: PasswordMenuTests.aNamePutRightIsTheOneAskedAbout
- A page that only asks you to confirm your password, one that's saved → nothing is asked.
  Test: PasswordMenuTests.confirmingASavedPasswordAsksNothing
- A pop-up that stays open after a sign-in → only the last login sent there is asked about as it closes, and not if that account was saved or changed since.
  Test: PasswordMenuTests.aStrongPasswordTakenSinceLeavesNothingToAsk
  Test: PasswordMenuTests.aLaterSignInLeavesNothingToAsk
  Test: PasswordMenuTests.aLoginChangedSinceIsNotAskedAbout
- A page that fills and sends its own password → nothing is offered.
  Test: PasswordSafetyTests.aPageCantOfferItsOwnPasswordForSaving
- Never → that site isn't asked again.
  Test: PasswordStoreTests.remembersNeverSaveForASite
- A private window → nothing is offered for saving, and a filled login isn't marked as used.
  No test yet.
- A private window's pop-up → nothing is offered for saving.
  Test: PasswordMenuTests.aPrivateWindowsPopUpOffersNothingToSave
- Use Strong Password → filled and saved at once as a pending login; the account's old password is replaced only after you say Update.
  Test: StrongPasswordTests.aStrongPasswordAsksBeforeReplacingTheOldOne
  Test: PasswordMenuTests.aStrongPasswordInAPopUpSettlesAsItCloses

## The Passwords window
- A login saved, changed or deleted, or a site you chose Never for, while the window is open and unlocked → the list has it at once, however long ago you unlocked.
  Test: PasswordsWindowTests.theListKeepsUpAfterTheUnlockRanOut
  Test: PasswordsWindowTests.aSiteYouChooseNeverForIsListedAtOnce
- ⌘F → the cursor goes to Search sites and usernames. Esc there clears it, also when nothing matched.
  Test: PasswordsWindowTests.findGoesToTheSearchAndEscClearsIt
- Reused → passwords used on more than one site; one account saved on several addresses of its site (www. or not, http or https) isn't.
  Test: PasswordHealthTests.reusedAcrossSitesOnly
  Test: PasswordHealthTests.oneSitesAddressesArentReuse
- A shown password changes, updated from a page → it goes back to dots until you show it again; used to sign in, it stays shown.
  Test: PasswordsWindowTests.aShownPasswordGoesBackToDotsOnceItChanges
- A site's icon arrives → its row and the pane beside it show it in place of the letter; icons are fetched only for the rows in view.
  Test: PasswordsWindowTests.iconsShowAsTheyArriveAndOnlyForRowsInView
- Go to another login or kind, or close the window, with changes to a login not saved → asks Save your changes? first, with Save, Don't Save and Cancel; with nothing changed it goes without asking, and locking drops them. A search leaves the login you're editing beside the list, also when it finds nothing; saved or canceled, it gives way to what the search found.
  Test: PasswordsWindowTests.leavingUnsavedChangesAsksFirst
  Test: PasswordsWindowTests.aSearchThatFindsNothingLeavesTheFieldsInView
  Test: PasswordsWindowTests.theSearchTakesOverOnceTheEditIsOver
  Test: PasswordsWindowTests.closingWithUnsavedChangesAsksFirst
  Test: PasswordsWindowTests.lockingDropsTheEditAndItsQuestion
- Give a login a username another login of its site has → a note says so, and the fields stay open.
  Test: PasswordsWindowTests.aUsernameTheSiteAlreadyHasSaysSo
- The list changes while you edit a login → its fields keep what you typed, and the cursor.
  Test: PasswordsWindowTests.theCursorStaysInTheFieldWhileTheListUpdates
- A page updates a login's password while you edit the login → saving a username or a note keeps the new password.
  Test: PasswordsWindowTests.savingANoteKeepsAPasswordUpdatedMeanwhile
- Delete → the login goes from the list at once and the next one is chosen; a second press right after deletes nothing. Allow Saving, and a password no longer weak or reused, go on to the next one too.
  Test: PasswordsWindowTests.deletingGoesOnToTheNextLogin
  Test: PasswordsWindowTests.allowingASiteGoesOnToTheNextOne
  Test: PasswordsWindowTests.aPasswordThatIsntWeakAnymoreGivesWayToTheNext
- Undo after Delete → the login is back just as it was, a generated password still marked as one; another login of the site is never changed.
  Test: PasswordsWindowTests.undoPutsADeletedLoginBackAsItWas
  Test: PasswordStoreTests.aDeletedLoginGoesBackAsItWas

## Password managers
- A password manager extension on in a profile → Zigzag stops filling and offering to save there until you choose; passwords brought over from another browser still fill.
  Test: ProfileChoiceTests.zigzagStepsAsideForAPasswordManagerUntilYouChoose
- Choose iCloud Passwords → Zigzag's filling and saving turn off; choosing Zigzag again brings back what was on before.
  Test: ProfileChoiceTests.iCloudPasswordsTurnsZigzagOffAndZigzagComesBackAsItWas
- Password manager in Settings › Passwords → Zigzag, iCloud Passwords, then each password manager extension installed and on, by name; one turned off or removed isn't listed.
  Test: ProfileChoiceTests.passwordManagerExtensionsAreListedAfterICloudByName
- A password manager extension on while Zigzag neither saves nor fills → it shows checked, not Zigzag; with several, the one you chose.
  Test: ProfileChoiceTests.aPasswordManagerShowsCheckedWhileZigzagStepsAside
- Choose a password manager extension → Zigzag's saving and filling turn off; choosing Zigzag again brings them back on.
  Test: ProfileChoiceTests.choosingAPasswordManagerTurnsZigzagOffAndZigzagComesBackOn
- A password manager extension you chose, one Zigzag doesn't know by name → counts as on, while it's on: Zigzag stops filling and offering to save, shows no key icon and leaves passkeys to it.
  Test: ProfileChoiceTests.aChosenExtensionZigzagDoesntKnowCountsAsOn
- A password manager's Safari extension, added from its app (From Apps on This Mac) → known by the app it comes in (1Password, Bitwarden, Dashlane, LastPass, Proton Pass, Keeper, NordPass, Enpass, RoboForm, Strongbox) and counted and listed as its Chrome extension is.
  Test: ProfileChoiceTests.aPasswordManagersSafariExtensionIsKnownByItsApp
  Test: ProfileChoiceTests.dashlanesSafariExtensionMakesZigzagStepAside
- An extension that turns the browser's own password saving off, the Chrome way (chrome.privacy) → listed under Password manager and counted as one, in that profile; once it clears that, or is turned off or removed, it isn't.
  Test: ProfileChoiceTests.anExtensionThatTurnsSavingOffIsAPasswordManager
  Test: ProfileChoiceTests.turningOffOrRemovingAnExtensionForgetsWhatItSet
- Extensions that read that setting → as in Chrome: the one that set it controls it, the others see another does.
  Test: ProfileChoiceTests.passwordSavingReadsWhoControlsIt
  Test: ExtensionScriptTests.passwordSavingIsKeptByZigzag
  Test: ExtensionScriptTests.theBridgeSendsPasswordSavingToZigzag
- 1Password waiting on its app → "1Password is waiting for you" only after you used it or a field just before; a background connect never shows it.
  Test: CompanionAppNoticeTests.aBackgroundConnectWithNoUseNeverShowsIt
  Test: CompanionAppNoticeTests.aClockSetBackSlightlyStillShowsItAtTheFirstLook
  Test: LooksAfterUseTests.itsLookedAtOnceAfterUsesAndNeverOnItsOwn

## Passkeys
- A site asks for a passkey while its page is waiting on one → the waiting request ends first, so the new one goes through.
  Test: PasskeyRequestsTests.aSecondRequestEndsTheWaitingOneFirst
- Close a page that waits for a passkey, a tab's or a sign-in window's, or go to another page in it → its request ends first, so passkeys go on working everywhere.
  Test: PasskeyRequestsTests.aRetiredPageEndsItsWaitingRequestFirst
  Test: PageReleaseTests.aClosedPopUpWindowLetsGoOfItsPageAndScripts
- Click a field the site marks for passkeys (autocomplete "webauthn") while its page waits for one → the fill menu lists the passkeys saved on this Mac for that site, by name, before your logins; with Fill saved passwords off, the passkeys alone.
  Test: PasskeySuggestionsTests.passkeysComeFirstThenLoginsThenPasswords
- Which passkeys → only those for the page's own site or the parent domain it names, and only those the request allows; never another site's or a public suffix's, never in a frame, a new-password field, a page not served securely, or AI apps' profile.
  Test: PasskeyRequestsTests.aPageCantListAnotherSitesPasskeys
  Test: PasskeySuggestionsTests.whichSitesAPageMayAskFor
  Test: PasskeySuggestionsTests.whereTheMenuMayListPasskeys
- Pick a passkey → the page's waiting request asks the Mac for that one; the Mac's sheet asks for Touch ID and the site gets the sign-in it waited for. Closed without signing in, the page waits again.
  Test: PasskeyRequestsTests.aPickedPasskeyAnswersTheWaitingRequest
  Test: PasskeyRequestsTests.aCancelledSheetWaitsAgain
- Before macOS has been asked → the menu shows Use a Saved Passkey; picking it, or Allow… beside Passkeys in Settings › Passwords, shows macOS's prompt, and Zigzag is then listed in System Settings › Privacy & Security › Access web browser passkeys. Nothing asks by itself, at launch or on a page.
  Test: PasskeySuggestionsTests.notAskedOffersToAskAndAsksNothing
  Test: PasskeySuggestionsTests.eachAnswerIsKept
- Allowed → the menu comes back with the site's passkeys where the same field is now, even if the prompt briefly took focus. It stays closed if you typed, moved to another field or opened another page.
  Test: PasswordMenuTests.passkeyAccessReturnsToTheSameFieldAfterThePrompt
  Test: PasswordMenuTests.passkeyAccessDoesNotFollowANavigationOnTheSameSite
- Settings › Passwords shows that access is allowed, with Open System Settings to change it.
  No test yet.
- Denied → no passkeys are listed and nothing is asked again; a site that asks for a passkey still gets the Mac's own sheet, as before.
  Test: PasskeySuggestionsTests.deniedListsNothing
- A password manager extension that brings its own passkeys on in the profile → Zigzag lists none there; iCloud Passwords doesn't count.
  Test: PasskeySuggestionsTests.whereTheMenuMayListPasskeys

## Site sign-in sheet
- A site asks for a name and password (HTTP sign-in) → a sheet on its tab; only the page's own site can ask, other sites' images and frames get nothing.
  Test: PasswordSafetyTests.savedSignInsAnswerOnlyTheirOwnSite
- It asks in a tab behind the one you're on, or while the window is minimized or Zigzag hidden → the page waits, and its sheet is there when you go to it. Close the tab, and it goes unanswered.
  Test: SiteSignInTests.aBackgroundTabAsksOnceYouGoToIt
  Test: SiteSignInTests.aPageOutOfSightKeepsItsQuestion
  Test: SiteSignInTests.closingATabAtTheBackEndsItsQuestion
- Such a tab is pictured for Show All Tabs, or for an AI app → what you're typing in keeps the keyboard; the sheet has it once you go to the tab.
  Test: SiteSignInTests.aQuestionPicturedOutOfSightLeavesTheKeyboard
- One login saved for that exact address → comes filled in; several, or one from another part of the site, wait behind Saved Passwords.
  Test: PasswordSafetyTests.signInSheetFillsInOnlyThisAddresssLogin
- An extension that answers sign-ins (1Password) → its name and password sign in, before the sheet or while it's up.
  Test: SiteSignInTests.aLateNameAndPasswordFillsTheSheet
- Go to another page, or press Stop, with the sheet up → it goes, unanswered, once that page arrives or the load stops. A page beside it waiting for the same sign-in then asks for itself, unless it was stopped or went elsewhere too.
  Test: SiteSignInTests.stopTakesTheSignInAway
  Test: SiteSignInTests.aPageStillWaitingAsksOnceTheOneThatAskedHasGone
  Test: SiteSignInTests.aWaitingPageStoppedTooNeverAsks
  Test: SiteSignInTests.aWaitingPagesRequestEndsWithIt
- Tabs side by side wait for the same sign-in, a site's or a proxy's → one sheet for both; close the tab it's on, and the other asks for itself. A tab anywhere else, left in front as the one that asks goes to the back, or zoomed over it, has its own sheet. Signing in on one sheet answers the others too; Cancel leaves them up.
  Test: SiteSignInTests.aTabLeftInFrontAsksForItself
  Test: SiteSignInTests.aPaneEnlargedOverTheOneThatAsksAsksForItself
  Test: SiteSignInTests.tabsAtTheBackEachAskOnceShown
  Test: SiteSignInTests.cancelInFrontLeavesTheTabAtTheBackAsking
  Test: SiteSignInTests.closingTheTabThatAsksLeavesTheOtherToAsk
- The site refuses what you entered → each of them asks again; none sends the refused one again by itself.
  Test: SiteSignInTests.aRefusedPasswordIsntSentAgainUnasked
- A minimized or hidden pop-up window wants the sign-in a tab asks for → what you enter there goes for it too; back in sight, it asks for itself.
  Test: SiteSignInTests.aHiddenPopUpWaitsOnTheTabThatAsks
- Stop while an extension is still being asked, then Reload → the new load asks for itself, with its own sheet.
  Test: SiteSignInTests.reloadAfterStopAsksAgain
- Stop with a second sign-in waiting behind the first, or behind a message from the page → it never shows; the message stays.
  Test: SiteSignInTests.stopTakesASignInStillWaitingToo
- The proxy pages go through asks to sign in, and the page it asks on stops or goes elsewhere → its sheet stays up, and its answer is for every page waiting.
  Test: SiteSignInTests.aProxysSignInStaysForEveryPageWaiting
