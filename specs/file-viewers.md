# File viewers

## Markdown
- Open a .md or .markdown file on your Mac → it shows formatted in the tab, with its pictures, and the address bar names the file.
  Test: MarkdownPageTests.aLocalFileOpensFormattedWithItsPicturesAndNoScripts
- A web page sent as text/markdown, or as text/plain at a .md address → shows formatted; other plain text isn't read as Markdown.
  Test: MarkdownPageTests.markdownResponsesAreTheOnesShown
  Test: MarkdownPageTests.aTextPlainMarkdownFileFromALocalServerOpensFormatted
- A file sent as a download, or past 16 MB → opens as it would without the viewer.
  Test: MarkdownPageTests.markdownResponsesAreTheOnesShown
- Tables, task lists, strikethrough and fenced code → shown as on GitHub; each heading gets GitHub's anchor.
  Test: MarkdownPageTests.rendersGitHubTablesTaskListsAndFencedCode
  Test: MarkdownPageTests.headingsGetGitHubAnchorsAndNeverTakeTheSourceAnchor
- Front matter at the start of a file (`key: value` lines between two `---`, as Jekyll, Hugo and Obsidian write it) → a quiet block above the text; it's no heading and doesn't name the tab.
  Test: MarkdownPageTests.frontMatterShowsApartFromTheText
- Raw HTML in the file → shown as text; comments are left out, and only plain inline tags like `<br>`, `<kbd>` and `<sup>` work.
  Test: MarkdownPageTests.rawHTMLAndScriptsShowAsTextAndNeverRun
- The page runs no scripts, frames or forms, whatever the file holds.
  Test: MarkdownPageTests.thePageRunsNothing
  Test: MarkdownPageTests.aLocalFileOpensFormattedWithItsPicturesAndNoScripts
- Links → go to the web, mail and phone links as usual; a local file's links to other local files open them; `javascript:`, `data:` and Zigzag's own pages lose their link and keep their words.
  Test: MarkdownPageTests.linksAndPicturesGoOnlyWhereAPageCould
  Test: MarkdownPageTests.theViewerKeepsTheFilesAddressAndSendsATabNowhereElseOfZigzags
- Click a local file's link to another local file → it opens in the tab; Back and Forward between the two show each again.
  Test: MarkdownPageTests.backAndForwardBetweenTheViewerAndAnotherLocalFileShowEachAgain
- Relative links and pictures → found next to the file, on your Mac or on the web.
  Test: MarkdownPageTests.relativeLinksAndPicturesResolveAgainstTheFile
- A picture beside a local file → shown only from the file's own folder, as a local page could read it; a link out of the folder isn't followed.
  Test: MarkdownPageTests.picturesBesideAFileStayInsideItsFolder
- Source at the top → the file's plain text; Preview goes back. Each tab keeps its own choice through a reload, and Back undoes it.
  Test: MarkdownPageTests.sourceSwitchShowsTheTextAndIsKeptPerTab
- A file of several MB → set off the main thread, Zigzag keeps answering while it opens.
  Test: MarkdownPageTests.aBigFileRendersQuicklyAndOffTheMainThread
- A Markdown file nested more than 64 levels deep (quotes, lists, emphasis or brackets) → it shows as plain text instead of formatted.
  Test: MarkdownPageTests.deepNestingShowsAsTextInsteadOfCrashing

## Text and code
- Open a .txt, .log or source file (.swift, .py, .js, .json5, Makefile, Dockerfile and the like) on your Mac → it shows in the tab in monospace with line numbers, and the address bar names the file.
  Test: FileViewerTests.aCodeFileOpensWithNumbersWrapAndRaw
- Copy Link or File › Share on a file from the web, in a tab, Zigzag Mini or an installed app's window → the file's own address, never the viewer's.
  No test yet.
- A web page sent as plain text, or as JavaScript, CSS or another text type → shows the same way at its own address.
  Test: FileViewerTests.whichResponsesOpenInAViewer
- A file in a language the viewer knows → comments, strings, numbers and keywords in light colors; plain text, and a file past 2 MB, without colors.
  Test: FileViewerTests.codeShowsAsNumberedLinesWithLightColors
  Test: FileViewerTests.languagesComeFromTheFilesName
- A .diff or .patch → added lines green, removed lines red.
  Test: FileViewerTests.codeShowsAsNumberedLinesWithLightColors
- Copy from the lines → the file's text, without the line numbers.
  Test: FileViewerTests.aCodeFileOpensWithNumbersWrapAndRaw
- Wrap at the top, on at first → long lines wrap to the window; off, they run on and the page scrolls sideways. Each tab keeps its own choice through a reload, and Back undoes it.
  Test: FileViewerTests.aCodeFileOpensWithNumbersWrapAndRaw
- Wrap off, then Raw, then Preview → Wrap is still off.
  Test: FileViewerTests.wrapStaysAsYouLeftItThroughRawAndPreview
- A local file the viewer doesn't know by name but macOS calls plain text → shows the same way; a local HTML or XML file → shown by WebKit as before.
  Test: FileViewerTests.whichResponsesOpenInAViewer
- A local file that isn't text after all (a .ts video, a binary .log) → opens as it would without the viewer.
  Test: FileViewerTests.whichResponsesOpenInAViewer
- A local text, Markdown, JSON or CSV file that names no encoding → a byte-order mark decides; else it reads as UTF-8 when it's valid UTF-8, as in Chrome; else as Latin 1.
  Test: FileViewerTests.theEncodingIsTheMarkElseUTF8ElseLatin1
  Test: FileViewerTests.localTextFilesShowAsUTF8ByTheirMarkOrAsLatin1
- A text, Markdown, JSON or CSV file from the web whose reply names a charset (gbk, Shift_JIS) → read in it, as WebKit would; a byte-order mark still decides first.
  Test: FileViewerTests.aWebTextFileIsReadInTheCharsetItNames
- Reload a local file → it's read from disk again; Back and Forward show it the same way.
  Test: FileViewerTests.aReloadShowsTheTextFileAsItIsNow
  Test: FileViewerTests.backAndForwardShowTextFilesAsUTF8Again
- A file the viewer can't fetch or read again (a site that turns its own fetch away, a local file grown past 16 MB) → opens as it would without the viewer, never an error page.
  Test: FileViewerTests.aFileTheViewerCantGetOpensWithoutIt

## JSON
- Open a .json, .jsonl or .geojson file, or a page sent as JSON (or as text/plain at a .json address) → it shows as a tree, keys in the file's order and numbers as written.
  Test: FileViewerTests.jsonShowsAsATreeThatFolds
  Test: FileViewerTests.jsonAndCSVFromALocalServerOpenInTheirViewers
- Click the arrow beside an object or array → it folds to `{…}` or `[…]`; a file past 2 MB opens with only its first two levels unfolded.
  Test: FileViewerTests.jsonShowsAsATreeThatFolds
  Test: FileViewerTests.jsonAndCSVFromALocalServerOpenInTheirViewers
- Copy from the tree → JSON, as the file has it.
  Test: FileViewerTests.jsonAndCSVFromALocalServerOpenInTheirViewers
- A string that is a web address → a link to it.
  Test: FileViewerTests.nothingInAFileBecomesMarkupOrRuns
- JSON that doesn't read → says on which line, and shows the file as text.
  Test: FileViewerTests.jsonThatIsntValidSaysWhereAndShowsAsText

## CSV and TSV
- Open a .csv or .tsv file, or a page sent as CSV → it shows as a table, the first row its header, each row numbered.
  Test: FileViewerTests.jsonAndCSVFromALocalServerOpenInTheirViewers
- Quoted fields → may hold commas, line breaks and `""` for a quote, as spreadsheets write them; a file separated by semicolons or tabs is read by them.
  Test: FileViewerTests.csvFieldsAreReadAsSpreadsheetsWriteThem
- Scroll down → the header stays at the top; columns of figures line up on the right, their headings too.
  Test: FileViewerTests.jsonAndCSVFromALocalServerOpenInTheirViewers
  Test: FileViewerTests.csvFieldsAreReadAsSpreadsheetsWriteThem
- A file of more than 10,000 rows → the table shows the first 10,000 and says so; Raw has them all.
  Test: FileViewerTests.aLongCSVShowsItsFirstRowsAndRawHasThemAll
- A file with a row of more than 1,000 columns → the table shows the first 1,000 and says so; Raw has them all.
  Test: FileViewerTests.aWideCSVShowsItsFirstColumnsAndRawHasThemAll

## Every file viewer
- Raw at the top (Source for Markdown) → the file's exact text; Preview goes back. Each tab keeps its own choice through a reload, and Back undoes it.
  Test: FileViewerTests.aCodeFileOpensWithNumbersWrapAndRaw
  Test: MarkdownPageTests.sourceSwitchShowsTheTextAndIsKeptPerTab
- Nothing in a file becomes markup or runs: the page runs no scripts, frames or forms.
  Test: FileViewerTests.nothingInAFileBecomesMarkupOrRuns
- A viewer's page links only within itself, never to another of Zigzag's pages.
  Test: FileViewerTests.viewerPagesLinkOnlyWithinThemselves
- A file sent as a download, a reply that isn't a whole successful one, or a file past 16 MB → opens as it would without the viewer.
  Test: FileViewerTests.whichResponsesOpenInAViewer
- A web page that reaches the tab as plain text (a site's service worker answering with it) while the site itself sends HTML → the page shows, never its HTML in a viewer; a tab that comes back at the viewer's address too.
  Test: FileViewerTests.aPageAServiceWorkerSendsAsTextShowsAsAPage
- A file of several MB → set off the main thread, Zigzag keeps answering while it opens.
  Test: FileViewerTests.bigFilesRenderQuicklyAndOffTheMainThread
- One bar at the top of every viewer, the same in each → the file's icon and name; Open in its app and Show in Finder for a file on your Mac; Wrap for text and code; Preview and Raw (Source for Markdown). The page or document takes the room under it.
  Test: FileViewerShots.everyFormatHasOneBarAndFillsTheTab
- A message, a site's question or the find bar over a file → under the file's bar, clear of its buttons; in a split, under its pane's strip too.
  Test: FileViewerShots.aToastAndTheFindBarSitUnderTheFilesBar
  Test: FileViewerShots.inASplitTheySitUnderTheStripAndTheFilesBar
  Test: MiniPDFTests.aPDFOnYourMacInZigzagMini
  Test: FileViewerShots.translatingAFileInZigzagMiniSpeaksUnderItsBar
  Test: MiniPDFTests.aMessageInAnInstalledAppMovesUnderAFilesBar
- Open in Zigzag Mini in the right-click menu of a file's tab or a folder's, from the web or on your Mac, or the tab let go outside the windows with ⌥ held → the file or the folder's list moves into Zigzag Mini, as a page or a PDF does.
  Test: TabToMiniTests.aFileInAViewerCanGo
- A file's tab → the file's icon as Finder shows it, a PDF's too; a file from the web, its site's icon.
  Test: FileViewerShots.aFileTabWearsItsFilesIcon
- Pinch, ⌘+ or ⌘− on a Markdown, text, code, JSON or CSV file → it zooms as a page does, in the same steps, kept for the viewer as a site's zoom is; ⌘0 → back to the default page zoom.
  Test: FileViewerShots.codeMarkdownAndPDFsZoomAsAPageDoes
- Print…, Export as PDF… or ⌘F on a Word or Excel document → the document prints, is saved and is searched as it shows; a rich text file prints and is saved, and Find is gray. A document Quick Look draws in a process of its own (PowerPoint) → all three are gray.
  Test: FileViewerShots.aDocumentPrintsAndIsSearchedAsItShows
  Test: FileViewerShots.aPresentationShowsInQuickLooksOwnProcess
- ⌘0 on a PDF → its pages fit the width again, as it opened; Actual Size in its right-click menu shows them at their printed size.
  Test: FileViewerShots.codeMarkdownAndPDFsZoomAsAPageDoes
- A PDF scrolled anywhere and left still, at any window size or zoom → what's on screen is drawn sharp and stays so, with nothing redrawn while it rests.
  Test: PDFPagesAtRestTests.aPDFAtRestAsksForNothingMore
- A PDF's window moved to a screen with more pixels → what's on screen and the sidebar's pages are drawn sharp for it, without a scroll.
  Test: PDFPagesAtRestTests.aScreenWithMorePixelsDrawsThePagesAgain
- A PDF's window made taller at the same width → the pages fill it at once, drawn sharp; made shorter → a page that fits has nothing blank to scroll into.
  Test: PDFPagesAtRestTests.aNewHeightAloneShowsMoreOrLessOfThePages
- A PDF's Pages and Contents sidebar → opens with the page you're on in sight, and so does Pages when you come back from Contents.
  Test: SafePDFTests.theSidebarOpensAtThePageYoureOn
- With VoiceOver, a PDF → every page is there by its number, read as you reach it, on screen or not; its links open with a press, and the pages in the sidebar are buttons, the one you're on selected.
  Test: SafePDFTests.voiceOverReadsEveryPageAndItsLinks
  Test: SafePDFTests.voiceOverPressesThePagesInTheSidebar
- A PDF with thousands of headings → opens without a pause, and Contents scrolls through all of them.
  Test: SafePDFTests.aLongContentsMakesOnlyTheRowsInView
- Find or Select All in a long PDF → pages you scroll to are drawn while the rest is still being read.
  Test: SafePDFTests.picturesGoBetweenALongFindsPages
- A tab closed while its PDF is still opening → the next PDF opens without waiting for it.
  Test: SafePDFTests.aPDFClosedAsItOpensGivesItsTurnBack
- At the end of a PDF → its last page is the one you're on, in the bar and the sidebar, even with pages before it still in view; ← from there goes to the nearest page before it that the view can still scroll up to.
  Test: SafePDFTests.theEndOfAPDFIsItsLastPage
- The pointer on a PDF's bar, the find bar or anything else over its pages → that bar's own, whatever text or link lies under it.
  Test: SafePDFTests.thePointerOnABarOverThePagesIsTheBars
- A PDF opened again → on the page you left; PDFs told apart only by what follows ? in their address each keep their own page, and what follows ? is never saved.
  Test: SafePDFTests.pdfsAtOneAddressKeepTheirOwnPlaces
- A link to a page of a PDF (report.pdf#page=42) → it opens on that page, or on the last if it has fewer. Reload, and Back or Forward from another page, keep the page you left; Back and Forward between two pages of the same PDF go to the page each address names.
  Test: MiniPDFTests.aLinkToAPageOfAPDFOpensThere
- A PDF on your Mac → the same bar at the top, with Open in its app and Show in Finder, and no Download in the PDF's own bar; a PDF from the web keeps Download there.
  Test: FileViewerShots.aPDFOnYourMacHasOpenAndShowInFinderNotDownload
- Download or ⌘S on a PDF from the web → saved under the name its server gives it, else its address's, ending in .pdf; one with neither is Document.pdf.
  Test: MiniPDFTests.aDownloadedPDFKeepsItsServersName
- A PDF or document that can't be saved → a message says so, and why when it's something you can fix, in Zigzag Mini and an installed app's window as in a tab.
  Test: MiniPDFTests.aFileThatCantBeSavedSaysSoInZigzagMini

## Office and Apple documents
- Open a Word, Excel, PowerPoint, Pages, Numbers, Keynote or RTF file on your Mac → it shows read-only in the tab in macOS's own Quick Look view, and the address bar names the file.
  Test: FileViewerTests.aDocxAndXlsxOnYourMacOpenInQuickLook
- Open a symbolic link to one → it shows the document it points to.
  Test: FileViewerTests.officeDocumentsNeverHoldUpTheApp
- A site sends one of those documents → it's fetched again with the tab's cookies into a private temporary folder, marked as downloaded, and shown the same way; the copy goes when the tab leaves it.
  Test: FileViewerTests.aWebDocumentDownloadsThenPreviews
- Quit while such a document shows → its copy goes too. One a private window showed when Zigzag stopped without quitting goes at the next launch, any other a day later.
  Test: FileViewerTests.webDocumentsLeaveNoCopyBehind
- Leave such a document open for days → its copy stays, so Download still saves it.
  Test: FileViewerTests.webDocumentsLeaveNoCopyBehind
- Download on such a document → saves the copy's bytes as they came; the tab holds the document on disk, not in memory too.
  Test: FileViewerTests.aWebDocumentDownloadsThenPreviews
- A document sent as an attachment, a form's reply, an error, or one past 200 MB → downloads as it would without the viewer.
  Test: FileViewerTests.responsesThatOpenInQuickLook
- A slim bar at the top → the file's name, Open in its app, and Show in Finder for a file on your Mac or Download for one from the web. Open in its app downloads a web file first, so changes are kept.
  Test: FileViewerTests.aDocxAndXlsxOnYourMacOpenInQuickLook
- The page under the viewer runs nothing and sends the tab nowhere; Quick Look reads the file out of process, as Finder's preview does.
  Test: FileViewerTests.responsesThatOpenInQuickLook
- A Word, Excel, PowerPoint or RTF document → opens fitting its page to the width, the whole page across in any window; pinch, ⌘+ or ⌘− zoom it in a page's steps and limits, laid out again sharp at each; ⌘0 fits it again.
  Test: FileViewerShots.aWordDocumentFitsItsWidthAndZoomsAsAPage
  Test: FileViewerShots.richTextZoomsInItsOwnViewWithThinScrollBars
- Each document's zoom → kept by its tab through Back and Forward.
  Test: FileViewerShots.aWordDocumentFitsItsWidthAndZoomsAsAPage
- Reload a document, or open it again in its tab → it's read from disk again, or fetched again from the web, and shows from its top at the zoom it had.
  Test: FileViewerTests.aReloadShowsADocumentAsItIsNow
  Test: FileViewerTests.aReloadFetchesAWebDocumentAgain
- Reload a web document when its site sends its sign-in page or an error instead, or can't be reached → the tab shows that, as reloading a page does.
  Test: FileViewerTests.aReloadShowsWhatTheSiteSendsInPlaceOfADocument
- A document's scroll bars → thin and shown while scrolling, unless System Settings shows scroll bars always.
  Test: FileViewerShots.richTextZoomsInItsOwnViewWithThinScrollBars
- A document Quick Look draws in a process of its own → its own pinch zooms it; ⌘+, ⌘− and ⌘0 are off.
  Test: FileViewerShots.aDocumentQuickLookDrawsApartTakesItsOwnPinch
- A PowerPoint deck → Quick Look draws its slides in a process of its own; opening any document never holds up the app.
  Test: FileViewerTests.officeDocumentsNeverHoldUpTheApp
  Test: FileViewerShots.aPresentationShowsInQuickLooksOwnProcess
- A document Quick Look can't show, or hasn't started showing after 10 seconds → "This document couldn't be shown." under the bar, with Open in its app.
  Test: FileViewerTests.officeDocumentsNeverHoldUpTheApp

## Folders
- Open a folder on your Mac → a list of its files with name, kind, size and date, instead of WebKit's bare listing; the address bar names the folder.
  Test: FileViewerTests.aFolderListsSortsAndOpens
- Click a column's heading → sorted by it; click it again → the other way. Size and date start largest and newest first.
  Test: FileViewerTests.aFolderListsSortsAndOpens
- Hidden files stay hidden; Show Hidden Files lists them, Hide Hidden Files hides them again.
  Test: FileViewerTests.aFolderListsSortsAndOpens
- Click a folder → its list; a file a tab shows (a page, picture, PDF, text, Markdown, Office or Apple document) → opens in the tab; any other file → Quick Look.
  Test: FileViewerTests.aFolderListsSortsAndOpens
- ⌘-click or middle-click a file or folder in the list → it opens in a tab behind, ⇧⌘-click in front, as a link does; the list stays, and a column's heading still sorts it.
  Test: FileViewerTests.aCommandClickInAFolderOpensATab
- One opened behind with the sidebar hidden → its row slides out for a moment, as a link's does.
  Test: FileViewerTests.aFolderOpenedBehindShowsItsRowWithTheSidebarHidden
- A symbolic link to a folder or file → listed under its own name, with the kind and size of what it points to, and a click opens that; /tmp, /var and /etc open as lists too.
  Test: FileViewerTests.linksInAFolderOpenWhatTheyPointTo
  Test: FileViewerTests.anAppBehindALinkHasItsIcon
- The list runs no scripts: sorting and hidden files are links to the same list, and it can send the tab only to itself or to Quick Look for a file in it.
  Test: FileViewerTests.aFolderPageSendsItsTabOnlyToItselfOrItsFiles

## Dark PDF pages
- Pictures in dark PDFs in Settings › Appearance, As They Are until changed → a PDF's dark pages show its pictures in their own colors.
  Test: SafePDFTests.aDarkPageKeepsItsPhotosColors
- Pictures in dark PDFs set to Dimmed → a dark page's pictures are drawn at 60% of their brightness, their colors kept; the paper and text are as before.
  Test: SafePDFTests.aDarkPagesPhotoIsDimmedWhenChosen
- Pictures in dark PDFs set to Grayscale → a dark page's pictures are drawn in grays, as bright as they were; the paper and text are as before.
  Test: SafePDFTests.aDarkPagesPhotoIsGrayWhenChosen
- A PDF's light pages → its pictures are as they are, whatever is chosen.
  Test: SafePDFTests.aLightPagesPhotoStaysWhateverIsChosen
- Pictures in dark PDFs → the choice is kept, and PDFs that are open are told as it changes.
  Test: PDFDarkPagesTests.theChoiceForPicturesIsKeptAndOpenPDFsAreTold

## PDF annotations
- A PDF with highlights or notes made in Preview or another app → they show on its pages as that app drew them; Zigzag only shows PDFs and adds no highlights or notes of its own. Download keeps the file to mark up elsewhere.
  Test: SafePDFTests.aPDFsOwnHighlightsShowOnItsPage
