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
or slow comes as an event of its own: `rows` (a page of a result), `chart` (a picture file), `terminal`.

To add a feature:

1. If its logic is in the Mac app's AppKit code, move the part that has nothing to do with the screen into
   `Workbench` (the Mac's tests must still pass), so that both windows use it.
2. In `Core.swift`, add what the window must know to the state, and a command for what it can do. Keep to JSON
   values; no pointers cross the interface.
3. In `Windows/DUX`, add the view. Give every control a person can act on an `AutomationProperties.AutomationId`
   (`Sql.Run`, `Ask.Input`) and a name: screen readers use them, and so do the scenes.
4. Add a test of the command to `Tests/DuxCoreTests`, and steps to a scene in `scripts/windows-ui/steps`.

Things that were learned the hard way:

- A control that takes clicks must say it handled the press (`args.Handled = true`). A press nobody handled goes
  up to the window's own scroll viewer, which takes the keyboard away. Test with real input (below).
- Use the system's brushes and styles (`ThemeResource`), so that light, dark and high contrast follow the system.
- Commands belong where they cannot be pushed out of sight at a small window size: in the row at the top.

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

`DUX_LOG=<file>` makes the core write a log.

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

The Mac's window is ahead in places. Among them: a value that is a list, a struct or a map is shown in the grid as
DuckDB writes it (`[1, 2, 3]`, `{'a': 1, 'b': [x, NULL]}`), in one cell; it does not open in place as on the Mac.
`docs/DEVELOPING.md`, "The shared code on Windows", lists what the shared code itself does differently there.

## Looking at the window

In a desktop session (not over ssh, not as a service):

```
powershell -ExecutionPolicy Bypass -File scripts\windows-ui\prove.ps1 [-Ask]
```

starts the app once for each scene in `scripts\windows-ui\steps`, works the window, and leaves pictures of it in
`build\windows\shots`. It fails when a step does not do what it says. Look at the pictures: a test cannot see that
something is ugly.

A scene is a text file of steps (`drive.ps1` lists them). Two kinds of input:

- Through UI Automation (`click`, `set`, `mode`): quick and exact, but it goes around the mouse and the keyboard.
  It cannot show that a click gives a control the keyboard.
- Real input (`clickat`, `type`, `key`, `focused`): the pointer is moved and pressed and keys are struck as the
  system sees a mouse and a keyboard do it. Use it for everything a person types into. The window must be
  on screen whole for it (`size 780 560`).

`theme dark` and `theme light` switch the system's setting; take pictures in both.
