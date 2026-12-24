# Third-party notices

Zigzag's code is licensed under the Apache License, Version 2.0; see [LICENSE](LICENSE). It builds
on, bundles, or is tested with the following works by others. Each stays under its own license, listed here
with its attribution. None of them is covered by Zigzag's license.

## Shipped in the app

### Sparkle

Software updates. Linked as a Swift package (`https://github.com/sparkle-project/Sparkle`, version 2.10.0 at
the time of writing; see `Package.resolved`) and embedded in the app as `Sparkle.framework`.

License: MIT, plus the external licenses for the code Sparkle itself includes. The full text, from
[Sparkle's LICENSE](https://github.com/sparkle-project/Sparkle/blob/2.10.0/LICENSE):

```
Copyright (c) 2006-2013 Andy Matuschak.
Copyright (c) 2009-2013 Elgato Systems GmbH.
Copyright (c) 2011-2014 Kornel Lesiński.
Copyright (c) 2015-2017 Mayur Pawashe.
Copyright (c) 2014 C.W. Betts.
Copyright (c) 2014 Petroules Corporation.
Copyright (c) 2014 Big Nerd Ranch.
All rights reserved.

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

=================
EXTERNAL LICENSES
=================

bspatch.c and bsdiff.c, from bsdiff 4.3 <http://www.daemonology.net/bsdiff/>:

Copyright 2003-2005 Colin Percival
All rights reserved

Redistribution and use in source and binary forms, with or without
modification, are permitted providing that the following conditions 
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR
IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT,
STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING
IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.

--

sais.c and sais.h, from sais-lite (2010/08/07) <https://sites.google.com/site/yuta256/sais>:

The sais-lite copyright is as follows:

Copyright (c) 2008-2010 Yuta Mori All Rights Reserved.

Permission is hereby granted, free of charge, to any person
obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

--

Portable C implementation of Ed25519, from https://github.com/orlp/ed25519

Copyright (c) 2015 Orson Peters <orsonpeters@gmail.com>

This software is provided 'as-is', without any express or implied warranty. In no event will the
authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial
applications, and to alter it and redistribute it freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not claim that you wrote the
   original software. If you use this software in a product, an acknowledgment in the product
   documentation would be appreciated but is not required.

2. Altered source versions must be plainly marked as such, and must not be misrepresented as
   being the original software.

3. This notice may not be removed or altered from any source distribution.

--

SUSignatureVerifier.m:

Copyright (c) 2011 Mark Hamlin.

All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted providing that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR
IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT,
STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING
IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```

### swift-markdown and swift-cmark

Reading Markdown files for the viewer. Linked as Swift packages: Apple's swift-markdown
([github.com/swiftlang/swift-markdown](https://github.com/swiftlang/swift-markdown), version 0.9.0) and the
cmark-gfm parser it builds on, swift-cmark
([github.com/swiftlang/swift-cmark](https://github.com/swiftlang/swift-cmark), version 0.9.0; see
`Package.resolved`).

```
Copyright (c) 2021-2023 Apple Inc. and the Swift project authors
Copyright (c) 2014, John MacFarlane
```

License: swift-markdown is under the Apache License, Version 2.0 with Runtime Library Exception
([LICENSE.txt](https://github.com/swiftlang/swift-markdown/blob/0.9.0/LICENSE.txt)). swift-cmark is under the
BSD 2-Clause license, with the MIT and other licenses of the code it includes, all in its
[COPYING](https://github.com/swiftlang/swift-cmark/blob/0.9.0/COPYING).

### Readability

Reader view. `Zigzag/Resources/Reader/Readability.js` and `Zigzag/Resources/Reader/Readability-readerable.js`
are Mozilla's Readability ([github.com/mozilla/readability](https://github.com/mozilla/readability)), the
engine behind Firefox's reader view, version 0.6.0, bundled unmodified.

```
Copyright (c) 2010 Arc90 Inc
```

License: Apache License, Version 2.0. The notice is kept in each file and in
`Zigzag/Resources/Reader/Readability-LICENSE.md`; the full license text is at
[apache.org/licenses/LICENSE-2.0](https://www.apache.org/licenses/LICENSE-2.0).

### Dark Reader

Dark pages. `Zigzag/Resources/DarkReader/darkreader.js` is the dynamic theme engine of
[Dark Reader](https://darkreader.org) ([github.com/darkreader/darkreader](https://github.com/darkreader/darkreader)),
from its `darkreader` npm package; `darkreader-fixes.config` is its site fixes
(`src/config/dynamic-theme-fixes.config`), unchanged. `darkreader.info.json` records the version both came from.

Changes made: `scripts/update-darkreader.sh` takes the package's proxy (`injectProxy`) out into
`darkreader-proxy.js`, unchanged, and changes `darkreader.js` in two places: it asks for the proxy with an event
instead of putting it into the page as an inline script, and a style rule waiting on a picture that failed to load
keeps the picture instead of dropping it from its value. Nothing else is changed.

License: MIT. The full text, from the package's LICENSE:

```
MIT License

Copyright (c) 2026 Dark Reader Ltd.

All rights reserved.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### EasyList, EasyPrivacy and EasyList China

Built-in ad and tracker blocking. `blocklist.json.lzfse` and `blocklist.hiding.json.lzfse` in
`Zigzag/Resources/Blocklists` are made from [EasyList](https://easylist.to/easylist/easylist.txt) and
[EasyPrivacy](https://easylist.to/easylist/easyprivacy.txt) by The EasyList authors
([easylist.to](https://easylist.to)), and from
[EasyList China](https://easylist-downloads.adblockplus.org/easylistchina.txt), the Chinese supplement to EasyList
([github.com/easylist/easylistchina](https://github.com/easylist/easylistchina)), under the same license.
`blocklist.info.json` records the list versions it was made from.

License: [Creative Commons Attribution-ShareAlike 3.0 Unported (CC BY-SA 3.0)](https://creativecommons.org/licenses/by-sa/3.0/),
as [easylist.to/pages/licence.html](https://easylist.to/pages/licence.html) gives it. (The lists are also offered
under the GNU GPL v3 or later; Zigzag uses them under CC BY-SA 3.0.)

Changes made: `scripts/update_blocklists.sh` downloads the three lists, joins them, converts the filters to WebKit
content-blocker rules, adds an exception so pages themselves open, puts the hiding rules in a list of their own, and
compresses both with LZFSE. The converted WebKit content-blocker JSON is an adaptation of EasyList, EasyPrivacy and
EasyList China, and is likewise licensed under CC BY-SA 3.0, not under Zigzag's license. Zigzag credits the lists in
Settings and in About Zigzag › Acknowledgments.

### Ghostery adblocker

Matching the community filter lists below against each site. `Zigzag/Resources/AdEngine/ghostery-adblocker.js` is
[@ghostery/adblocker](https://github.com/ghostery/adblocker) (version 2.20.3) by Ghostery GmbH, with the packages it
uses, bundled unmodified and unminified into one script by `scripts/update_ad_engine.sh`. It runs in a JavaScript
context of its own inside Zigzag; Zigzag's own code talks to it from a separate file
(`Zigzag/Resources/AdEngine/ad-engine.js`), which is Zigzag's, under the Apache License.

```
Copyright (c) 2017-present Ghostery GmbH. All rights reserved.
```

License: [Mozilla Public License, Version 2.0](https://mozilla.org/MPL/2.0/), for @ghostery/adblocker and the
@ghostery and @remusao packages bundled with it; MIT for tldts-core and tldts-experimental (Copyright (c) 2017
Thomas Parisot, 2018 Rémi Berson). The bundled script is the Source Code Form; the full license texts and the list of
bundled packages are in `Zigzag/Resources/AdEngine/ghostery-adblocker-LICENSE.txt`, which ships beside it.

### Autoconsent

Cookie banners. `Zigzag/Resources/Autoconsent/autoconsent.playwright.js` and
`Zigzag/Resources/Autoconsent/autoconsent-compact-rules.json` are DuckDuckGo's
[Autoconsent](https://github.com/duckduckgo/autoconsent), from its `@duckduckgo/autoconsent` npm package (its
`dist/autoconsent.playwright.js` and `rules/compact-rules.json`), bundled unmodified by `scripts/update-autoconsent.sh`;
`autoconsent.info.json` records the version. It runs in a script world of its own inside Zigzag; Zigzag's own code that
talks to it (`Zigzag/Web/CookieBanners.swift`) is Zigzag's, under the Apache License.

License: [Mozilla Public License, Version 2.0](https://mozilla.org/MPL/2.0/). The bundled files are the Source Code
Form; the full license text is in `Zigzag/Resources/Autoconsent/autoconsent-LICENSE.txt`, which ships beside them.

### Chrome extension API names

Filling in the Chrome extension APIs WebKit doesn't have. `Zigzag/Resources/Extensions/chrome-api.json` lists the
names of Chrome's extension namespaces, functions, events, constants and permissions, taken by `scripts/chrome-api.py`
from the type definitions in Google's [chrome-types](https://github.com/GoogleChrome/chrome-types) npm package, which
are built from Chromium's API schemas. Only the names are kept; none of the package's text or code is.

License: the chrome-types package is under the [Apache License, Version 2.0](https://www.apache.org/licenses/LICENSE-2.0).

### Public Suffix List

Telling one site from another (which part of an address is the site, as in `bbc.co.uk`).
`Zigzag/Resources/public_suffix_list.txt` is the [Public Suffix List](https://publicsuffix.org) by Mozilla and its
contributors, with comments removed; the source form is at
[publicsuffix.org/list/public_suffix_list.dat](https://publicsuffix.org/list/public_suffix_list.dat).

License: [Mozilla Public License, Version 2.0](https://mozilla.org/MPL/2.0/).

### HSTS preload list

Knowing which sites may only be reached over a secure connection, so their certificate warnings have no way past.
`Zigzag/Resources/hsts_preload.txt` is made by `scripts/update-hsts-preload.py` from Chromium's
[transport_security_state_static.json](https://chromium.googlesource.com/chromium/src/+/main/net/http/transport_security_state_static.json):
only the host names of its `force-https` entries are kept, one a line, `=` before a name whose subdomains aren't
covered. Taken from Chromium at `ae2874435a43aeef98ad724bcd90b06d07d1d8c8`.

License: BSD-style, from [Chromium's LICENSE](https://chromium.googlesource.com/chromium/src/+/main/LICENSE):

```
Copyright 2012 The Chromium Authors

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### Top-level domains

Telling an address from a search in the address bar. `Zigzag/Resources/tlds.txt` is the list of top-level domains
published by the [Internet Assigned Numbers Authority](https://www.iana.org/domains/root/db)
([data.iana.org/TLD/tlds-alpha-by-domain.txt](https://data.iana.org/TLD/tlds-alpha-by-domain.txt)), lowercased.
IANA publishes it freely, without restrictions on its use.

## Downloaded by the app, not shipped

Zigzag doesn't include these. Each Mac downloads them from their publishers when Zigzag starts and again as they
expire, as any ad blocker's users do, and keeps them in Zigzag's own folder in Application Support.

### uBlock Origin's filter lists

"uBlock filters", "uBlock filters – Quick fixes" and "uBlock filters – Unbreak", by Raymond Hill and the uBlock
Origin contributors ([github.com/uBlockOrigin/uAssets](https://github.com/uBlockOrigin/uAssets)), downloaded from
uBlock Origin's own addresses (ublockorigin.github.io, ublockorigin.pages.dev, cdn.jsdelivr.net). Zigzag uses their
scriptlet and site-specific hiding filters.

License: [GNU General Public License v3.0](https://github.com/uBlockOrigin/uAssets/blob/master/LICENSE). Zigzag
credits the lists in Settings › Privacy and in About Zigzag › Acknowledgments.

### uBlock Origin's scriptlets

The scriptlets those lists name, from [uBlock Origin](https://github.com/gorhill/uBlock) by Raymond Hill, as Ghostery
publishes them for its engine (cdn.ghostery.com/adblocker/resources/ublock-resources-json). Zigzag checks each
download against the SHA-256 Ghostery names it by, and runs them in the pages the lists name.

License: [GNU General Public License v3.0](https://github.com/gorhill/uBlock/blob/master/LICENSE.txt).

## Used to build, not shipped

### SafariConverterLib

`scripts/update_blocklists.sh` downloads and builds AdGuard's
[SafariConverterLib](https://github.com/AdguardTeam/SafariConverterLib) (v4.3.1) as a separate command-line
tool to convert the filter lists. It's licensed under GPL-3.0. None of its code is in this repository or in the
app; only the rules it outputs (above) ship.

### XcodeGen

[XcodeGen](https://github.com/yonaskolb/XcodeGen) generates `Zigzag.xcodeproj` from `project.yml`. MIT
license. A build tool only.

## Test fixtures, not shipped

### custom-progress-bar.crx

`ZigzagTests/Fixtures/custom-progress-bar.crx` is an unmodified copy of the Chrome Web Store package for
"Custom Progress Bar for YouTube" (version 4.0.25, extension ID `nbkomboflhdlliegkaiepilnfmophgfg`, by
[custom-progressbar.com](https://custom-progressbar.com)). It's used only by `CRXPackageTests` to check that a
genuinely signed store package is accepted and a tampered one refused. It belongs to its authors, is not
covered by Zigzag's license, and is not part of the app. "YouTube" is a trademark of Google LLC. It isn't in this repository: the tests that use it are skipped without it.

### firefox-profile, firefox-two-keys, firefox-primary-password, firefox-older

`ZigzagTests/Fixtures/firefox-profile`, `firefox-two-keys`, `firefox-primary-password` and `firefox-older` are synthetic:
`scripts/make_firefox_fixture.py` writes them from NSS's documented formats, with made-up logins. They contain no
third-party code or real data.

## Names and marks

Zigzag mentions other browsers (Arc, Chrome, Safari, Firefox, Zen, Edge, Brave, Dia, Vivaldi, Opera, Comet, Helium, Yandex, Whale, Chromium, Thorium, Orion) to import
from them, and popular websites in onboarding and site search. The bundled `Zigzag/Resources/Onboarding/avoidxray.png`
is the logo of AvoidXray, which is also made by Zigao Wang; it's used to show that site in onboarding. Some site
icons are loaded from their owners' servers when shown. These names, logos and icons belong to their owners; their use here doesn't mean an
endorsement, and they aren't covered by Zigzag's license.
