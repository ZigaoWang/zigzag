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

## Text and code
- Open a .txt, .log or source file (.swift, .py, .js, .json5, Makefile, Dockerfile and the like) on your Mac → it shows in the tab in monospace with line numbers, and the address bar names the file.
  Test: FileViewerTests.aCodeFileOpensWithNumbersWrapAndRaw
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
- Scroll down → the header stays at the top; columns of figures line up on the right.
  Test: FileViewerTests.jsonAndCSVFromALocalServerOpenInTheirViewers
  Test: FileViewerTests.csvFieldsAreReadAsSpreadsheetsWriteThem
- A file of more than 10,000 rows → the table shows the first 10,000 and says so; Raw has them all.
  Test: FileViewerTests.aLongCSVShowsItsFirstRowsAndRawHasThemAll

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
- A file of several MB → set off the main thread, Zigzag keeps answering while it opens.
  Test: FileViewerTests.bigFilesRenderQuicklyAndOffTheMainThread
- One bar at the top of every viewer, the same in each → the file's icon and name; Open in its app and Show in Finder for a file on your Mac; Wrap for text and code; Preview and Raw (Source for Markdown). The page or document takes the room under it.
  Test: FileViewerShots.everyFormatHasOneBarAndFillsTheTab
- A file's tab → the file's icon as Finder shows it, a PDF's too; a file from the web, its site's icon.
  Test: FileViewerShots.aFileTabWearsItsFilesIcon
- Pinch, ⌘+ or ⌘− on a Markdown, text, code, JSON or CSV file → it zooms as a page does, in the same steps, kept for the viewer as a site's zoom is; ⌘0 → back to the default page zoom.
  Test: FileViewerShots.codeMarkdownAndPDFsZoomAsAPageDoes
- ⌘0 on a PDF → its pages fit the width again, as it opened; Actual Size in its right-click menu shows them at their printed size.
  Test: FileViewerShots.codeMarkdownAndPDFsZoomAsAPageDoes

## Office and Apple documents
- Open a Word, Excel, PowerPoint, Pages, Numbers, Keynote or RTF file on your Mac → it shows read-only in the tab in macOS's own Quick Look view, and the address bar names the file.
  Test: FileViewerTests.aDocxAndXlsxOnYourMacOpenInQuickLook
- A site sends one of those documents → it's fetched again with the tab's cookies into a private temporary folder, marked as downloaded, and shown the same way; the copy goes when the tab leaves it.
  Test: FileViewerTests.aWebDocumentDownloadsThenPreviews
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
- The list runs no scripts: sorting and hidden files are links to the same list, and it can send the tab only to itself or to Quick Look for a file in it.
  Test: FileViewerTests.aFolderPageSendsItsTabOnlyToItselfOrItsFiles

## PDF highlights and notes
- Select text in a PDF, then Highlight in the bar or the right-click menu → it's highlighted in the color picked last; the dot beside Highlight picks among five calm colors, and picking one with text selected highlights it in that color.
  Test: PDFHighlightTests.aLocalPDFTakesEachChangeAndUndoTakesItBack
  Test: PDFHighlightTests.theHighlighterHighlightsWhatYouSelectNext
- Highlight with nothing selected → highlighting stays on: the next text you select becomes a highlight, until you click Highlight again or press Esc.
  Test: PDFHighlightTests.theHighlighterHighlightsWhatYouSelectNext
- Click a highlight, then Delete, or Remove Highlight in its right-click menu → it goes; its menu also changes its color.
  Test: PDFHighlightTests.aPickedHighlightGoesWithDelete
- Add Note… on a highlight → a note, kept as you close its panel; a small marker by the highlight's first line opens it again.
  Test: PDFHighlightTests.aLocalPDFTakesEachChangeAndUndoTakesItBack
- A PDF on your Mac → each change goes into the file as it's made, as standard annotations Preview shows; opened again, the highlights and notes are there.
  Test: PDFHighlightTests.highlightsAreSavedIntoThePDFAndComeBack
  Test: PDFHighlightTests.aLocalPDFTakesEachChangeAndUndoTakesItBack
- Each change written into a PDF on your Mac → written off the main thread, so a big PDF or a slow disk doesn't hold up the window.
  Test: PDFHighlightTests.aLocalPDFTakesEachChangeAndUndoTakesItBack
- ⌘Z → takes back the last highlight, color or note, in the file too; ⇧⌘Z does it again.
  Test: PDFHighlightTests.aLocalPDFTakesEachChangeAndUndoTakesItBack
- A PDF from the web, or a file that can't be written → highlights stay until it's closed; Save a Copy… or the bar's download keeps them, and closing its tab asks first.
  Test: PDFHighlightTests.aWebPDFAsksBeforeItsHighlightsGo
- Such a PDF closed any other way (Close Other Tabs, picked rows, Unload Page, deleting its space, closing the window, quitting) → it asks as ⌘W does, one PDF at a time on its own tab, and Cancel closes nothing; its tab doesn't sleep until they're saved or let go.
  Test: PDFHighlightTests.everyWayAWebPDFClosesAsksFirst
- Highlights are written by the sandboxed PDF helper; Zigzag only checks they're a PDF's bytes and writes them to the file you opened.
  Test: PDFHighlightTests.whatTheHelperWritesIsCheckedFirst
  Test: SafePDFTests.theAppHasNoPDFReaderOfItsOwn
