# Translation

## The offer
- A page in one of the languages in System Settings › Language & Region, or the one Settings › Translation translates into → no offer, unless that language is set to Always Translate.
  Test: PageTranslatorTests.aPageInAnyOfYourLanguagesIsntForeign
- An English page marked `lang="en-IN"`, or with no `lang` → read as English.
  Test: PageTranslatorTests.anEnglishPageMarkedEnINIsEnglish
- An English page marked with another language (`hi`, `IN`) → still English; `lang` only counts when the text agrees.
  Test: PageTranslatorTests.aWrongLangOnAnEnglishPageIsNotBelieved
- An English page with a few words in Hindi or Chinese → English.
  Test: PageTranslatorTests.anEnglishPageWithAFewHindiAndChineseWordsIsEnglish
- A Chinese site whose posts are in English → English.
  Test: PageTranslatorTests.aChinesePageOfEnglishPostsIsEnglish
- A list of language names in their own scripts (हिंदी, मराठी, বাংলা and more) → never read as one of them.
  Test: PageTranslatorTests.aLanguagePickerOnAShortEnglishPageIsNotHindi
- A web app of short labels and buttons, with `lang="en"` or none (the CloudKit console) → no offer: only sentences, about 200 characters of them, are read for a language, and with nothing declared only text the recognizer is sure of (0.8 or more, well ahead of the next guess).
  Test: PageTranslatorTests.aWebAppWithShortEnglishLabelsIsntAnotherLanguage
- A page that says it's in a language (`lang`, else a Content-Language meta, else the server's Content-Language) → read as that language when it has too little prose to tell by.
  Test: PageTranslatorTests.aDutchPageMarkedNlIsDutch
  Test: PageTranslatorTests.aLanguageSaidOutsideLangCounts
- A page with no `lang` and paragraphs of Dutch → Dutch, offered to a reader who doesn't read Dutch.
  Test: PageTranslatorTests.aDutchPageWithNoLangIsDutch
- An English page for a reader whose languages are Chinese only → offered, from English; with English in their languages too → no offer.
  Test: PageTranslatorTests.anEnglishPageIsOfferedToAChineseReaderOnly
- The offer asks "Translate this page from Dutch?", with Translate, a … menu (Always Translate Dutch, Never Translate Dutch, Never Translate This Site, Translation Settings…) and ×, on one line at the top of the page.
  Test: PageTranslatorTests.theOfferAsksToTranslateFromThePagesLanguage
  Test: PageTranslatorTests.theOfferAndTheTranslatedNoteFitOnOneLine
- A page loads in a tab you aren't on, or in a page of a split you aren't in → nothing shows; go to it and it's offered, or translated with Always Translate, as if it had loaded in front of you.
  Test: PageTranslatorTests.aPageLoadedInTheBackgroundIsOfferedWhenYouGoToIt
  Test: PageTranslatorTests.theOtherPageOfASplitIsOfferedWhenYouGoToIt
  Test: PageTranslatorTests.aPageLoadedInTheBackgroundIsTranslatedWhenYouGoToIt
- Another toast is up, like Undo after closing tabs → it stays, and the offer comes once it has gone, if you're still on the page.
  Test: PageTranslatorTests.anOfferWaitsUntilAnotherToastHasGone
  Test: PageTranslatorTests.closingTabsOntoAnotherPageOffersItAfterUndo
- Click a download, or a link you then stop, while the page is being translated → the translation goes on to its end.
  Test: PageTranslatorTests.aLinkThatHasNotAnsweredDoesntEndATranslation
- Leave the tab and come back → it's not offered or translated again, also after Show Original, until another page or a reload is in it.
  Test: PageTranslatorTests.aPageLoadedInTheBackgroundIsOfferedWhenYouGoToIt
  Test: PageTranslatorTests.aPageLoadedInTheBackgroundIsTranslatedWhenYouGoToIt

## A page that changes
- Text added or changed while a page shows translated (more of a feed, comments opened) → translated too, only what's new; code, fields, what you're editing and `translate="no"` stay as they are, and Zigzag's own translations never come back to be translated again.
  Test: PageTranslatorTests.textAddedOrChangedWhileTranslatedIsTranslatedToo
- Another route of the same page (pushState) → still translated, and its text is translated as it arrives. Show Original puts back all of it, including what was translated later, and stops following the page.
  Test: PageTranslatorTests.aNewRouteIsTranslatedAndShowOriginalPutsAllOfItBack
  Test: PageTranslatorTests.aTranslatedPageStaysTranslatedOnARouteOfItsOwn
- A long page → translated all the way down, a round at a time, what's on and near the screen first.
  Test: PageTranslatorTests.aLongPageIsTranslatedAllTheWayDownWhatsOnScreenFirst

## While a page is translated
- Reader on a translated page → the article in translation, its title too. Translate or Show Original with Reader up → the article follows, at the place you're reading.
  Test: PageTranslatorTests.readerShowsATranslatedPageTranslated
  Test: PageTranslatorTests.theArticleInReaderIsTranslatedWithItsPage
  Test: PageTranslatorTests.theTitleInReaderIsTheTranslatedHeading
- A formula (MathML) on a page → it stays as it is, as code does, and so do the styles inside a drawing (SVG); a drawing's labels are translated.
  Test: PageTranslatorTests.formulasAndADrawingsStylesAreLeftAlone
- Another page arrives in the tab while the one before is still being read → it isn't taken as translated; it's translated or offered on its own.
  Test: PageTranslatorTests.aPageArrivingWhileOneIsReadIsntTakenAsTranslated
- Another toast comes up meanwhile, like Undo → progress leaves it up, and "Translating…" shows again once it has gone. The translate button shows the page is still being translated. A translation you ask for shows at once.
  Test: PageTranslatorTests.translatingLeavesAnotherToastUp
- The page is translated while that other toast is still up → it stays, without "Translated from Dutch" in its place; the translate button shows the page is translated.
  Test: PageTranslatorTests.translatingLeavesAnotherToastUp
  Test: PageTranslatorTests.aPageLoadedInTheBackgroundIsTranslatedWhenYouGoToIt
- Go to another tab → the toast about the page you left goes with it, and any other toast stays.
  Test: PageTranslatorTests.translatingLeavesAnotherToastUp
- Text a translated page adds or changes → translated without a toast, also when you go to another tab and come back.
  Test: PageTranslatorTests.catchingUpSaysNothingWhenYouComeBack
