# The zigzag command

The `zigzag` command for coding agents in a terminal (#214): the MCP server's tools from a shell. It's a thin client
of the same server, under the same setting, choice of tabs and Stop as AI apps; it adds no tool and no way in of its
own.

## Installing it
- The command → in Zigzag.app/Contents/Helpers/zigzag, signed with the app.
  Test: CommandLineToolTests.theAppCarriesTheCommand
- Zigzag › Install Command Line Tool… → asks first, then links ~/.local/bin/zigzag to the command in the app (zigzag-dev for the dev build), so it updates with Zigzag; asking again changes nothing.
  Test: CommandLineToolTests.linksTheCommandIntoTheFolder
- A link there to a Zigzag that has moved → replaced with one to this Zigzag.
  Test: CommandLineToolTests.aLinkToAnotherZigzagIsReplaced
- A file, or a link to anything but a Zigzag, already there → left as it is, and the notice says so.
  Test: CommandLineToolTests.somethingElseThereIsLeftAlone
- Zigzag running from its disk image or a download → no link; the notice asks to move it to Applications first.
  Test: CommandLineToolTests.notFromTheDiskImage

## Getting in
- Let AI apps use Zigzag on → a socket in Zigzag's folder, readable by you alone; off, Stop or quitting → none.
  Test: MCPSocketTests.stoppingRemovesTheSocket
  Test: MCPSocketTests.quittingRemovesTheSocket
- Any program but Zigzag's own command, signed by the same team, even one running as you → refused before its request is read.
  Test: MCPSocketTests.otherProgramsAreRefused
  Test: MCPSocketTests.theRequirementNamesTheTeamAndTheCommand
- The signed command → its calls go to the same endpoint and tools as AI apps', without the key, as its own client, which no app over HTTP can be.
  Test: MCPSocketTests.theSignedCommandGetsIn
  Test: MCPSocketTests.theCommandUsesTheSameEndpoint
  Test: MCPSocketTests.theCommandHasNoSessions
- Stop on the strip → the command is refused like every AI app.
  Test: MCPSocketTests.theCommandUsesTheSameEndpoint
- The strip on a tab it uses → names it Command Line Tool.
  Test: MCPSocketTests.theCommandUsesTheSameEndpoint

## Commands
- tabs, open, go, back, forward, reload, switch, close, release, read, links, snapshot, screenshot, click, type, press, scroll, wait, upload, sign-in → each runs the server's tool of the same use, one per tool, with --tab for a tab's id.
  Test: CLITests.eachCommandRunsItsTool
  Test: CLITests.everyCommandIsAServerTool
- A command whose tool the choice under AI apps can use doesn't offer → refused, saying so.
  Test: CLITests.exitCodesMeanOneThingEach
- A target that looks like a ref (e12) → a ref; anything else → a CSS selector.
  Test: CLITests.refsAndSelectors
- A wrong command line → said on stderr, nothing sent.
  Test: CLITests.mistakesAreSaid
- help, version and skill → answered without Zigzag; skill prints a SKILL.md for that version.
  Test: CLITests.helpVersionAndSkillNeedNoZigzag

## What it prints
- A snapshot → as Zigzag wrote it, refs and all, between the page-content lines.
  Test: CLITests.snapshotsPrintAsWritten
- Other answers → as lines, with what pages wrote still between the page-content lines.
  Test: CLITests.dataPrintsAsLinesInsideTheFence
- An answer after a page's dialog was dismissed → the answer once, then what was asked and dismissed.
  Test: CLITests.aDismissedDialogIsSaidOnceAfterTheAnswer
- --json → Zigzag's whole answer as JSON.
  Test: CLITests.jsonIsTheWholeAnswer
- screenshot → the picture saved to a file, its path printed.
  Test: CLITests.picturesGoToAFile
- Several screenshots in the same second → a file each.
  Test: CLITests.picturesTakenAtOnceHaveNamesOfTheirOwn
- Exit codes → 0 done, 1 the command didn't work on the page, 2 wrong usage, 3 Zigzag not open or AI apps off, 4 refused, 5 anything else; errors on stderr.
  Test: CLITests.exitCodesMeanOneThingEach
