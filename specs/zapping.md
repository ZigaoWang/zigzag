# Zapping

## Zapped elements
- Zap an element → it stays hidden on that site on every visit; zapping it again keeps it once.
  Test: SiteBoostsTests.zapsAreKeptForTheSite
- Zap Element over a frame, like an ad or an embedded video → the frame is outlined as the pointer comes onto it, and a click zaps it without reaching it.
  Test: SiteBoostsTests.aFrameIsZappedRatherThanClicked
  Test: SiteBoostsTests.framesInAShadowRootAreZappedRatherThanClicked
- Scroll with the pointer on a frame Zap Element outlines → the list or pane the frame is in scrolls, else the page.
  Test: SiteBoostsTests.theWheelOverAnOutlinedFrameStillScrolls
- A page whose policy blocks inline styles → Zap Element outlines and zaps there too, and its zaps and custom style hold on every visit.
  Test: SiteBoostsTests.aFrameIsZappedRatherThanClicked
  Test: SiteBoostsTests.aPageThatBlocksInlineStylesKeepsItsZaps
- Zap an element with a class name or id a kept selector can't hold, like Tailwind's `@container` → it's kept by its other names, else its place on the page, and hidden like any other.
  Test: SiteBoostsTests.namesASelectorCantHoldAreLeftOut
- Click something Zap Element can't keep a selector for → “That can’t be zapped. Try something around it.”
  Test: SiteBoostsTests.anElementThatCantBeKeptSaysSo
- Zap an element → it's named by what it says about itself: its aria-label, title or alt, else its heading or first line of text.
  Test: SiteBoostsTests.zapsAreNamedByWhatTheElementSays
- A zap from before names were kept → named from its selector, like #list › li.
  Test: SiteBoostsTests.zapsKeptBeforeNamesStillRead
- The “3 zapped” row in Site Controls → lists each zapped element, newest first, with its name, its selector under it and ×.
  Test: SiteBoostsTests.aZapRowShowsItsNameAndSelector
- × on one zapped element → only that one shows again on the open page, without a reload; the rest stay hidden.
  Test: SiteBoostsTests.removingAZapShowsItOnTheOpenPage
- × on one zapped element → it stays shown on later visits; the others keep their order.
  Test: SiteBoostsTests.oneZapComesOffAndTheRestStayInOrder
- Settings › Privacy › Site Permissions → lists the same zapped elements, each with its own ×.
  Test: SiteBoostsTests.settingsListsEachZapWithItsOwnRemove
- In a private window → zaps and their removal stay in that window.
  Test: SiteBoostsTests.aPrivateWindowKeepsItsOwnCopy
