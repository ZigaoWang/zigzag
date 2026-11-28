# File viewers

## Text files
- Open a text file on your Mac that names no encoding (.txt, .md, .json, a log or source file) → a byte-order mark decides; else it shows as UTF-8 when it's valid UTF-8, as in Chrome; else as Latin 1, as before.
  Test: PlainTextEncodingTests.utf8MarkdownAndTextFilesShowAsUTF8
  Test: PlainTextEncodingTests.aUTF16FileWithAByteOrderMarkShows
  Test: PlainTextEncodingTests.aLatin1FileStillShows
  Test: PlainTextEncodingTests.theEncodingIsTheMarkElseUTF8WhenValid
- Reload such a file → it's read from disk again; Back and Forward show it the same way.
  Test: PlainTextEncodingTests.aReloadShowsTheFileAsItIsNow
  Test: PlainTextEncodingTests.backAndForwardShowTheFileAsUTF8Again
- HTML and XML files, pages from the web and anything that names its encoding → read as WebKit reads them.
  Test: PlainTextEncodingTests.onlyLocalTextWithNoCharsetIsRead
