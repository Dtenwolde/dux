# DUX for Windows: for developers

DUX for Windows is the same app as on the Mac with a window made for Windows. This page says how it is put
together, how to build and test it, and how to check a change by looking at the window.

## How it is put together

| Part | Where | What it is |
| --- | --- | --- |
| The window | `Windows/DUX` | A WinUI 3 program in C# (Windows App SDK, .NET 8), not packaged, with .NET and the Windows App SDK beside it. Views and nothing else: no SQL, no model, no file handling. |
| The core | `Sources/DuxCore` | A library with a C interface (`DuxCore.dll`), built from this Swift package. It holds the engine (`DuckDBEngine`), the same models as the Mac app's windows (`Workbench`), asking (`Assistant`, `AssistantLlama`), charts (`VegaLite`, drawn with GDI+ through `CWinGraphics`) and Terminal mode (the system's pseudo-console and the terminal emulation). |
| The installer | `Windows/Installer/DUX.wxs` | A Windows Installer package for one person, one for x64 and one for ARM64. |
| The build | `scripts/build-windows.ps1` | Fetches or builds everything, pinned and checked. Its head says what each step does. |
| Looking at the window | `scripts/windows-ui` | `drive.ps1` works the window from outside, `prove.ps1` runs the scenes in `steps/`. |

There is no web view, no inference outside the computer, one copy of DuckDB, and only DuckDB's public interface.

### The interface between window and core

Four functions (`Sources/DuxCore/Entry.swift`, `Windows/DUX/Core.cs`), all called on the window's thread, which is
the process's main thread and the core's main actor:

- `dux_start(argumentsJSON, callback)` starts the core; the callback gets events.
- `dux_call(commandJSON)` is a command: `{"cmd": "run"}`, `{"cmd": "setText", "text": "…"}`. The answer is JSON.
- `dux_pump()` lets the core's waiting work run. The window calls it on a timer.
- `dux_free`, `dux_last_error`.

The window holds no state of its own beyond what is on screen. The core says `{"event": "state"}` when something
changed; the window then asks for the state (`{"cmd": "state"}`) and shows it (`MainWindow.Render`). What is large
or slow comes as an event of its own: `rows` (a page of a result), `chart` (a picture file), `terminal`. A result
is named by its target: `sql` (the editor's), `ask:<id>` (one of an answer's), `summary` (a table's rows).

What a view shows is made in `Workbench`, as values, by code that both the Mac's tests and the Windows tests
run: `AskOutline` (a conversation: questions, steps with their statements, text, results, proposals, what
waits), `AskStart` (the start page), `SidebarOutline` (the tree of databases, its menus, what a click does) and
`SummaryOutline` (a table's summary). The wording and the rules are the Mac's; `Sources/DuxCore/AskCore.swift`
and `SidebarCore.swift` put them into the state and take the commands; the views are `AskPane.cs`,
`TurnView.cs`, `SidebarPane.cs` and `SummaryPane.cs`.

To add a feature:

1. If its logic is in the Mac app's AppKit code, move the part that has nothing to do with the screen into
   `Workbench` (the Mac's tests must still pass), so that both windows use it.
2. In `Core.swift`, add what the window must know to the state, and a command for what it can do. Keep to JSON
   values; no pointers cross the interface.
3. In `Windows/DUX`, add the view. Give every control a person can act on an `AutomationProperties.AutomationId`
   (`Sql.Run`, `Ask.Input`) and a name: screen readers use them, and so do the scenes.
4. Add a test of the command to `Tests/DuxCoreTests`, and steps to a scene in `scripts/windows-ui/steps`.

### The SQL editor

The text is in the system's own text box (`Windows/DUX/SqlEditor.cs`), so typing, the input methods, selection,
the clipboard, undo, the context menu and what a screen reader reads are the system's. The box does not paint
its letters; the editor paints them over it in the colours of their tokens, each line where the box says it
stands (`GetRectFromCharacterIndex`), and only the lines on screen. Around it are the line numbers, the marks of
statements that were run, the band of the cursor's line and the mark of an error. In high contrast the box paints
its own letters in the system's colours and nothing is coloured.

Everything the editor knows about SQL is the core's (`Sources/DuxCore/Editing.swift`), which keeps an
`EditorSession` (`Sources/Workbench/Editor/EditorSession.swift`) for every tab. The session has the Mac editor's
rules on the same code (`SyntaxSnapshot`, `SyntaxColoring`, `EditorCommands`, `EngineFormatter`,
`ExecutionLedger`): the window says what changed (`edit`) and where the cursor is (`caret`), and gets back the
change to make, which it makes through the box's selection so that Undo takes it back as one step. The colours
are `EditorPalette` (the Mac's palette; a test holds the two together).

| Keys | What they do |
| --- | --- |
| Ctrl+Enter, F5 | Run the statement the cursor is in, or every statement the selection touches |
| Ctrl+Shift+Enter | Run All |
| Esc while something runs, Ctrl+Break | Cancel |
| Ctrl+Shift+F | Format SQL: the statement of the cursor, or those of the selection |
| Shift+Alt+F | Format All SQL |
| Ctrl+/ | Make the line a comment, or the comment a line again |
| Tab, Shift+Tab | Move the selected lines in or out |
| Alt+Down, Alt+Up | Go to the next or the previous statement |
| Ctrl+F, Ctrl+H, F3, Shift+F3 | Find, replace, the next and the previous place |
| Ctrl+Plus, Ctrl+Minus, Ctrl+0 | Larger, smaller, the usual size of the letters |

No key is Ctrl+Alt with a letter: that is AltGr, which types characters on many keyboards. The Format button's
menu has when the editor formats by itself (while typing, as on the Mac, unless chosen otherwise).

### Around the modes: the menu, Settings, the help, About, the models

A WinUI window has no menu bar. The Mac's commands are in one menu behind the button with the three dots at the
right of the title bar (F10 opens it), in the Mac's menus as menus inside it: DUX, File, Edit, Query, View,
DuckDB, Help. So a command has the same path on both platforms, and the help can name it. Which commands there
are, where they stand, and their keys on both platforms is one list, `AppCommands` in
`Sources/Workbench/Commands/AppCommands.swift`. A test on the Mac holds it against the menu bar the Mac app
builds (`Tests/AppTests/HelpTests.swift`), command by command and key by key; the window for Windows builds its
menu and its keys from it (`MainWindow.Around.cs`). A command says what it is on Windows: in the menu (with keys,
and whether the menu has to listen for them or the editor already does), the system's (minimise, quit), the
Mac's only, not built yet (with what it waits for), or a place another part fills.

| Keys on Windows | Command | On the Mac |
| --- | --- | --- |
| F10 | The menu | the menu bar |
| Ctrl+, | Settings… | ⌘, |
| F1 | DUX Help | ⌘? |
| Ctrl+N, Ctrl+Shift+N | New Window, New Terminal Window | ⌘N, ⌥⌘N |
| Ctrl+T, Ctrl+W, Ctrl+Shift+T | New Tab, Close Tab, Reopen Closed Query Tab | ⌘T, ⌘W, ⌥⌘T |
| Ctrl+O | Open… | ⌘O |
| Ctrl+Shift+W (and Alt+F4) | Close Window | ⇧⌘W |
| Ctrl+Z, Ctrl+Y | Undo, Redo | ⌘Z, ⇧⌘Z |
| Ctrl+Tab, Ctrl+Shift+Tab | Show Next, Previous Query Tab | ⌃⇥, ⌃⇧⇥ |
| Ctrl+1, Ctrl+2, Ctrl+3 | Ask, SQL, Terminal | ⌘1 (Editor), ⌘2 (Terminal) |
| F11 | Full Screen | the system's ⌃⌘F |

The editor's keys are in the table of the section above; the menu names them and does not listen for them a
second time. `AppCommands.keyProblems()` (a test wants it empty) finds a key that is there twice, a key of the
editor's taken for something else, and Ctrl+Alt with a letter. Ctrl+Shift+L and Ctrl+Shift+E are kept free for
the live preview and the window of extensions. In the terminal the keys go to the client, except the modes'
keys, F1, F10 and F11.

Settings and the help are pages over the mode's view (`PageHost` in `MainWindow.xaml`; `SettingsPage.cs`,
`HelpPage.cs`), with a way back at the top left, Esc and Alt+Left. About and the list of models from the menu are
dialogs (`AboutDialog.cs`, `ModelsList.cs`); the same list is the first thing in the Ask section of Settings.

- **Settings.** The lines are values made by `SettingsOutline` (`Sources/Workbench/Settings`): each line with the
  name it is kept under, its words, what it can be set to and whether Windows has it. The Mac's four panes are four
  sections. A setting is kept under the same name as on the Mac, through the same classes (`AppSettings`, now in
  the target `AppBasics`, `WorkbenchSettings`, `AskSettings`). A line whose feature Windows does not have yet is
  not shown; `SettingsOutline.leftOut()` lists them with the reason. `DUX_SETTINGS=<name>` keeps the settings
  under another name (the scenes and the tests use it, so that they never change a person's).
- **The help.** The pages for Windows are files of their own, `Resources/Help/windows/*.md`, because they describe
  another window: they are read by the same code as the Mac's (`HelpDocument`), filled with this window's menu
  and the app's own figures, searched by the same search, and shown by the window's own text controls, never by a
  browser. `Tests/WorkbenchTests/AroundTheModesTests.swift` holds them against the menu, the settings and the
  words in the window's code, on both platforms. The build copies them to `Help` beside the program.
- **About.** `AboutOutline` says the version, the DuckDB inside and whose work is in the app; the licences are
  files in `Licenses` beside the program, which the build copies from `ThirdParty`.
- **The models.** `ModelsOutline` gives the list with the Mac's words and buttons (the Mac's list takes its
  buttons from the same code). `DUX_MODEL_CATALOGUE=<file>` offers a list of one's own from an address on this
  computer, for the scenes: `scripts/windows-ui/model-server.ps1` serves small files slowly, or breaks off.

Where another part of the app has to add something there is one switch, `Core.features` in
`Sources/DuxCore/AroundCore.swift` (`livePreview`, `editorHelp`, `updates`): naming a feature there brings its
lines of Settings and its commands of the menu, in the Mac's places and words. The updater's own controls go
into `SettingsPage.UpdatesPlace`, at the end of General, and its command is `app.updates` (DUX > Check for
Updates…).

Things that were learned the hard way:

- A control that takes clicks must say it handled the press (`args.Handled = true`). A press nobody handled goes
  up to the window's own scroll viewer, which takes the keyboard away. Test with real input (below).
- Use the system's brushes and styles (`ThemeResource`), so that light, dark and high contrast follow the system.
  A brush looked up in code (`Application.Current.Resources[...]`) is the theme's of that moment and stays so
  when the theme changes: name it in markup instead (a style or a template made with `XamlReader`).
- A job that drives the window must not open a console window of its own: it takes the keyboard away mid-scene.
- `DUX_LOG=<file>` also gets `<file>.window`: what the window says when something in it fails.
- Commands belong where they cannot be pushed out of sight at a small window size: in the row at the top.
- An element can be the child of one panel only. Make a new one for a view that is made anew; adding the old one
  again ends the app ("No installed components were detected").
- A brush taken from the resources in code belongs to the theme of that moment. What stays on screen across a
  change of theme must be given its brushes again (`ActualThemeChanged`); what is made anew gets the right ones.
- A panel has no element for screen readers: put the `AutomationId` on a control or a text inside it.
- The window tells the core what changed, not the whole text: a 450 KB script cost 35 ms per keystroke through
  the JSON interface, the change alone costs 13 ms. `prove.ps1` types into a 5,000-line script and fails when half
  of the keystrokes take more than 50 ms to be on screen (`DUX_EDITOR_TIMING=<file>` makes the editor write them
  down: length, lines, then milliseconds of painting, from key to paint, in the handler, in the core).
- `GetRectFromCharacterIndex` counts from the box's inner text view, throws for an empty text, and says nonsense
  for a character far out of sight; and a rectangle's height is not the distance of two lines (16 against 16.27
  at 14 pixels), which adds up over 5,000 lines.
- A button's access key (Alt+F) also answers to Shift+Alt+F. A key of the editor with Alt in it must not share
  its letter with an access key.

## Building

On Windows 10 or 11 with Visual Studio's C++ tools, Swift and .NET's SDK 8 (the head of the script says how to get
each):

```
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1 toolchain engine llama
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1 app          # build\windows\DUX\DUX.exe
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1 installer    # build\windows\dist\*.msi
```

For ARM64 on an x64 machine, set `ARCH=arm64` and run the same steps (`engine llama app installer`). It needs
Visual Studio's component "MSVC ARM64 build tools". The products are beside the x64 ones (`build\windows\DUX-arm64`).
What is built that way cannot run on the machine that built it.

`app` makes the documentation pack the assistant looks things up in (`docs`: the documentation's sources at the
commit pinned in `scripts/build-docs-pack.sh`, fetched with git and cut into passages as the Mac build cuts them;
the two packs hold the same passages). Git must be on the `PATH` for it.

The window's packages are pinned: `Windows/DUX/packages.lock.json` names every package and its hash for both
architectures, and the build restores in locked mode, so a package that is not as the file says stops it. After
changing a `PackageReference`, write the file anew with
`dotnet restore Windows\DUX\DUX.csproj -r win-x64 --force-evaluate` (and once with `-r win-arm64`) and commit it.

While working on the window alone, `dotnet build Windows\DUX\DUX.csproj -p:Platform=x64 -r win-x64` and
`swift build --product DuxCore` are quicker; copy both products into one folder with what `app` puts there.

`app` also makes the sample data of Ask's start page (`demo`: the Palmer penguins as two Parquet files, from the
sources and with the checksums that `scripts/build-demo-data.sh` pins for the Mac build) and puts it beside the
program (`Demo\penguins`), so both installers carry it.

`DUX_LOG=<file>` makes the core write a log.
`DUX_WINDOW_STATE=<folder>` keeps what the window remembers about itself (the sidebar's width, whether it is
shown) in that folder instead of the person's. `DUX_ASK_SCRIPT=<file>` plays answers from a file in place of a
model (`Sources/DuxCore/ScriptedAsk.swift` says how it is written; `scripts/windows-ui/ask-script.json` is one):
the statements run and the tables and charts are their results, only the sentences are the file's. The scenes
use both.

## Signing

The build signs nothing by itself. `sign-list` writes the list of files that need a signature (ours, and what
arrives unsigned from others, such as Swift's runtime); `sign-app` and `sign-installer` hand the list to the
program named by `DUX_SIGNER`; `verify-signed` fails unless everything is signed and time-stamped. A release is
made as `app`, `sign-app`, `installer`, `sign-installer`, `verify-signed`. `installer` takes the folder as it is,
and checks that making the installer did not change a file of it. Files their publishers signed (DuckDB's client
and library, Microsoft's) are never signed again.

## Tests

```
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1 test
```

runs the tests of everything the core is made of, and of the core itself (`Tests/DuxCoreTests`: commands in,
state and events out, against the real engine, without a window). `TEST_FILTER=DuxCoreTests` runs only those.
Set `TEST_TEMP` to a folder outside your home folder (the head of the script says why).

## What the window does not show yet

The Mac's window is ahead in places. In the editor: completion, signatures, documentation on hover, Apply Fix,
Rename, Go to Definition and the live preview are not there yet (their logic is in `Workbench`). In Ask: the
Column Explorer of a result ("Columns"), the recent files on the start page, sources that open the
documentation, the model list (choosing among several models, deleting one, importing a GGUF file), renaming
and reordering conversations, colours in the statements. In the sidebar: dragging a name into the editor, and
the summary's distribution of a column's values. Among the rest: a value that is a list, a struct or a map is shown in the grid as
DuckDB writes it (`[1, 2, 3]`, `{'a': 1, 'b': [x, NULL]}`), in one cell; it does not open in place as on the Mac.
`docs/DEVELOPING.md`, "The shared code on Windows", lists what the shared code itself does differently there.

## Looking at the window

In a desktop session (not over ssh, not as a service):

```
powershell -ExecutionPolicy Bypass -File scripts\windows-ui\prove.ps1 [-Ask] [-Only 7,9]
```

starts the app once for each scene in `scripts\windows-ui\steps`, works the window, and leaves pictures of it in
`build\windows\shots`. It fails when a step does not do what it says. Look at the pictures: a test cannot see that
something is ugly.

A scene is a text file of steps (`drive.ps1` lists them). Two kinds of input:

- Through UI Automation (`click`, `set`, `mode`): quick and exact, but it goes around the mouse and the keyboard.
  It cannot show that a click gives a control the keyboard.
- Real input (`clickat`, `type`, `key`, `paste`, `focused`; also `rclickat`, `dblclickat`, `dragedge`, `wheel`):
  the pointer is moved and pressed and keys are struck as the system sees a mouse and a keyboard do it. Use it
  for everything a person clicks or types into. The pointer cannot leave the screen, and a window of 1200 by 800
  may be larger than the screen: `drive.ps1` moves the window so that what is clicked is on it.

The scenes of Ask and of the sidebar (10 to 14) run without a model: their answers are played from
`ask-script.json`. `-Ask` adds the scene that asks the model on the computer a question (minutes without a
graphics card).

`theme dark` and `theme light` switch the system's setting; take pictures in both.
