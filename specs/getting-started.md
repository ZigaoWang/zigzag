# Getting Started

## The welcome
- ⌘N, New Window in the Dock icon's menu or a click on the Dock icon, with the welcome up → the welcome comes forward and no other window is made; the browser window waiting behind it opens once the welcome is done.
  Test: SessionSafetyTests.askingForAWindowDuringTheWelcomeMakesNone
- ⌘N from a browser window open in front of the welcome → a new window, as usual.
  Test: SessionSafetyTests.aNewWindowInFrontOfTheWelcomeIsShown
- Return held down, or Continue or Skip double-clicked → one step on, never past a step you haven't seen.
  Test: WelcomeStepTests.aHeldReturnGoesOneStep
  Test: WelcomeStepTests.aDoubleClickOnContinueGoesOneStep
- Back to a step already answered → it shows that answer, and Continue keeps it: ads still shown after Show Ads, and a site unpicked is a favorite no more.
  Test: WelcomeStepTests.backKeepsTheAdsAnswer
  Test: WelcomeStepTests.anUnpickedSiteIsNoFavorite
- Importing → the line about your Mac's password shows only while a browser macOS asks about (Chrome or one like it) comes over with its passwords or sign-ins.
  Test: WelcomeStepTests.thePasswordLineShowsOnlyWhereMacOSAsks
- The last browser is done → so is the import step, with Continue ready at once.
  Test: WelcomeStepTests.aQuickImportIsOverAtOnce

## What the ring marks
- Open a new tab → the ring is around New Tab in the sidebar, scrolled into sight if it's out of view; while that row isn't shown (off in Settings › Sidebar, with tabs in the space), nothing is ringed.
  Test: TutorialTests.theFirstStepRingsNewTab
  Test: TutorialTests.theFirstStepScrollsNewTabIntoSight

## Skip
- Skip on a step → the next step's own card, at once, with no word that the skipped one was done; the ring moves to what the next step points at, or goes away if it points at nothing.
  Test: TutorialTests.skipGoesStraightToTheNextStep
- Skip only skips the step the card shows → a burst of clicks, or a click while the card is changing, skips one step at most.
  Test: TutorialTests.aBurstOfSkipsSkipsOneStep
- A step done, its card fading into what changed → a click where Skip was skips nothing.
  Test: TutorialTests.skipDuringADoneNoteSkipsNothing
- A panel or a Zigzag Mini open that isn't the step's → the card fades out and takes no clicks, nor does VoiceOver find it, until it's closed.
  Test: TutorialTests.theCardTakesNoClicksWhileItsAside
- Skip on the last step → the last card, Start Browsing, as when every step is done.
  Test: TutorialTests.skipGoesStraightToTheNextStep
- Skip on Make a space with only one space → going back to your first space is skipped with it: there's no other space to go back from.
  Test: TutorialTests.skippingTheOnlySpaceSkipsGoingBack
- Help › Getting Started after skipping → from the first step, nothing skipped remembered, one guide in the window.
  Test: TutorialTests.restartAfterSkipsStartsClean
- × on a step's card → the same card asks End the tour?, the ring and the step left as they are: Keep Going goes back to the card that was showing, End Tour ends the guide, and doing the step meanwhile moves on as usual.
  Test: TutorialTests.endTourAsksFirst

## What covers the card
- The space editor open during Make a space → the card sits beside it in the page with a gap between them, at its usual height, and goes back to the middle once the editor closes.
  Test: TutorialTests.theCardIsBesideTheSpaceEditor
- A Zigzag Mini open during the ⇧-click step → the card sits clear of it, beside, above or below it, in the window; the ring is never under it.
  Test: TutorialTests.theCardIsBesideZigzagMini
- Start Browsing on the last card → the space's accent, the same as every primary button; hovered, a lighter step of that color.
  Test: TutorialTests.startBrowsingStaysInTheSpacesAccent
