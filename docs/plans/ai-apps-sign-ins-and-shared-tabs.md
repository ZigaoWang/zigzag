# AI apps: sign-ins on approval, and shared tabs (#607)

Parts 2 and 3 of #607, for the optional, off-by-default MCP server. Zigzag is a calm browser for people, not an
agentic one: all of this is invisible unless AI apps are on, lives under Settings › Automation, and says "AI apps".

## One setting: AI apps can use

Settings › Automation › **AI apps can use** replaces the Run AI apps in the background switch:

- **All your tabs**: every tab of your windows but private ones (what the switch off did).
- **Only tabs you give them**: new.
- **Their own window, in the background**: the AI Apps window and profile (what the switch on did).

Existing users keep what they had: the switch off maps to All your tabs, on to their own window. The
`RunsAIAppsInBackground` key stays the background choice, so `--headless` reads it as before; `AIAppsCanUse` keeps
which of the other two. Someone who turns AI apps on for the first time starts on Only tabs you give them.

## Only tabs you give them

- Give a tab from its sidebar row menu (**Give to AI Apps**) or the command bar (**Give This Tab to AI Apps**). The
  first time, a sheet says what it means. Never offered for private windows, Zigzag's own pages or the AI Apps
  profile's tabs.
- `list_tabs` lists only given tabs and the tabs the app opened. Any other id gets the same error as a closed tab,
  so ids can't be probed. A tool with no id uses the only tab there is, else asks which.
- `open_tab` opens in the background in your front window, at most 10 of the app's own at once and 10 new ones a
  minute for all apps together, and the tab counts as theirs. It's on the AI Apps profile, never yours: signed in only
  to sites you allowed with `request_sign_in`. It isn't saved with the session or kept for Reopen Closed Tab. A tab
  you give stays in your profile, since you handed it over. `activate_tab` is refused, `screenshot` works out of sight, `close_tab` closes only the app's own tabs, and
  the new `release_tab` hands a tab back without closing it.
- A given tab's sidebar row shows AI apps' sparkles glyph (the same as their space's key) after the title, in the
  title's quieter ink, no glow, no stock tooltip; clicking it takes the tab back. The bar over the page says "You gave this tab to AI apps"
  with Take Back, and while an app works there, "*App* is using this tab" with Take Back beside Stop.
- A grant ends on Take Back (glyph, bar, menu, command bar), `release_tab`, closing the tab, Stop, another choice in
  Settings, Reset Key or quitting. Grants are never saved. Take Back bumps the same generation Stop does, so a tool in
  flight stops before it acts again.
- Enforced at the one gate every tool already goes through: `MCPBrowser.tabs(of:)` and `locate(_:)`, with
  `MCPSafety.refusal(notGiven:)` checked again after every wait.

## Use my sign-in (their own window only)

- Tool `request_sign_in(site, reason?)`, listed only in the background. Zigzag shows its own card in your front
  window: "Let *App* use your sign-in to github.com?", what is copied and from which profile, the app's reason in
  quotes on its own quieter line, a From menu of your profiles that have cookies for the site, Don't Allow and Allow.
- Allow has no default key (Return does nothing, Escape is Don't Allow) and takes no click for its first second.
  With no window of yours, or Zigzag not in front, a notification only brings up the card; it has no Allow.
- On Allow, only cookies whose domain is that registrable site or a subdomain are copied from the chosen profile into
  the AI Apps profile, as they are. Never passwords, passkeys, certificates, storage or other sites. The tool answers
  with a count; no MCP response ever carries a cookie's name or value.
- Refused without a card: a public suffix (com, co.uk, github.io), an IP address, localhost, a non-web address,
  Zigzag's own pages, and a site none of your profiles is signed in to. One pending card per app; a 10-minute cooldown
  after Don't Allow; 3 asks a minute.
- Google, Apple, Microsoft and Facebook sign-ins get one more line saying what else they open.
- Settings › Automation › Sign-ins You Gave AI Apps lists each site with where it came from and the day, and Take
  Back, which removes that site's cookies and website data from the AI Apps profile and reloads its tabs there. The
  row says the site may still count the session as yours until you sign out in your own space. Deleting the AI Apps
  profile forgets every grant.

## Known limits

- Which sites you have cookies for: `request_sign_in` answers at once for a site none of your profiles has cookies
  for, and shows a card otherwise, so an app can tell the two apart. Bounded by 3 asks a minute and a 10-minute
  cooldown per site, kept for all apps together, since an app's name is its own say.
- Names: the app's name is what it calls itself, cut to 40 characters on one line; an app can call itself anything.
  The card and the bar should say "from an AI app: *name*" so a name can't pass for Zigzag's own words.
- Partitioned cookies: WebKit gives no public way to tell a partitioned cookie apart, so the site's cookies are copied
  as WebKit hands them back.
- Take Back removes the site's own cookies and website data (the site and its subdomains). What the session spread
  to other domains in the AI Apps profile (a sign-in that redirected through another site) stays until you clear it.
- Profile stores: asking for a sign-in reads every profile's cookies, which makes a profile's data store on disk if
  nothing had used it yet.
- A page an app's tab opens in a new window stays on the AI Apps profile, but isn't the app's to use.

## Not in this version

- Splits: a given pane shows the bar, but the row glyph is on rows of one page only.
- Several selected rows given at once.
- A cursor dot at each click and a per-action line on the bar.
