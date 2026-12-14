# DUX for Windows: for developers

DUX for Windows is the same app as on the Mac with a window made for Windows. This page says how it is put
together, how to build and test it, and how to check a change by looking at the window.

## How it is put together

| Part | Where | What it is |
| --- | --- | --- |
| The window | `Windows/DUX` | A WinUI 3 program in C# (Windows App SDK, .NET 8), not packaged, with .NET and the Windows App SDK beside it. Views and nothing else: no SQL, no model, no file handling. |
| The core | `Sources/DuxCore` | A library with a C interface (`DuxCore.dll`), built from this Swift package. It holds the engine (`DuckDBEngine`), the same models as the Mac app's windows (`Workbench`), asking (`Assistant`, `AssistantLlama`), charts (`VegaLite`, drawn with GDI+ through `CWinGraphics`) and Terminal mode (the system's pseudo-console and the terminal emulation). |
| Updates | `Windows/DUX/Updates`, `Windows/UpdateFeed` | Looking for a new version, checking it, installing it; and the tool that writes and signs the feed. See "Updates". |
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
program named by `DUX_SIGNER`; `verify-signed` fails unless everything is signed and time-stamped. (The
workflow, below, names no program: it runs `sign-list`, signs the files of the list in a step of its own, and
then `verify-signed`.) A release is
made as `app`, `sign-app`, `installer`, `sign-installer`, `verify-signed`. `installer` takes the folder as it is,
and checks that making the installer did not change a file of it. Files their publishers signed (DuckDB's client
and library, Microsoft's) are never signed again.

## Updates

An installed DUX looks for a new version by itself, about once a day, and when "More" (the button with three
dots in the title bar) > Check for Updates… is chosen. It offers what it finds with the release notes
(Install Update, Skip This Version, Remind Me Later), fetches the installer when told to, and on Install and
Relaunch closes, lets Windows Installer replace it, and opens again. "Check for updates automatically" in the
same menu switches the daily look off. Nothing is fetched or installed without the person's word. The code is
in `Windows/DUX/Updates` and `Windows/DUX/MainWindow.Updates.cs`; no library is used for it.

**What is trusted.** The feed is one file, `dux-update-windows.json`, on the newest release
(`WINDOWS_UPDATE_FEED_URL` in `release/release.env`). It names the newest version and, for x64 and ARM64, the
installer's address, size and SHA-256, and it is signed: ECDSA with P-256 and SHA-256, which Windows and .NET
check themselves. The app holds the public key (`WINDOWS_UPDATE_PUBLIC_KEY`, built in by `app`) and reads
nothing of a feed whose signature is not from that key. An installer is run only if its size and SHA-256 are
the ones in the signed feed, only by Windows' own `msiexec`, for the account. A release that is not above the
installed version is never offered, and the installer filed under a kind of processor must be the one for it.
`Windows/DUX/Updates/UpdateFeed.cs` describes the file.

**What a check sends.** One request for the feed, to `github.com` (which sends it on to GitHub's file host),
and one for the installer when an update is agreed to. Each says `dux/<version>` as the program that asks,
and nothing else: no identifier, no cookie, nothing about the person, the computer or the data. A test holds
this (`ACheckSaysWhoAsksAndNothingElse`).

**A copy that does not update itself** says so in the menu, and its commands are grey there: one built without
a key (as this repository is until a key is made), and one that was not put in place by the installer (the
folder `app` makes).

**The key, once.** Whoever releases makes a key pair and keeps the private key out of the repository:

```
dotnet run --project Windows\UpdateFeed -- new-key <file for the private key>
```

prints the public key, which goes into `release/release.env` as `WINDOWS_UPDATE_PUBLIC_KEY` (it is not a
secret). With OpenSSL: `openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out <file>`, and
`openssl pkey -in <file> -pubout -outform DER | base64` for the public key. The private key (the text of that
file) is given to the release as the environment variable `DUX_UPDATE_SIGNING_KEY`, in the workflow from a
secret of the signing environment. Every copy released before the key was set updates by hand, once. To
change the key later, put both public keys in the setting (with a comma) for a release or two.

**In a release.** `feed` (which `installer` and `sign-installer` run) writes the feed from the installers in
`build\windows\dist`; with `DUX_UPDATE_SIGNING_KEY` it signs it, and reads it back the way an app does. The
notes are `release/notes/<version>.md`. `verify-signed` fails when a key is set and the feed is not signed with
it, or does not describe the installers beside it. `app` and `installer` must be given the same `DUX_BUILD`: the
program's fourth number is what an update is compared by.

**Tests.** `scripts\build-windows.ps1 test-updates` runs `Windows/DUX.Tests`: a feed that was changed, one
without a signature, one signed with another key, an older release, the installer of the other kind of
processor, a download that was changed, and what a request carries. Every key in them is made for the run.
`scripts\windows-ui\prove-update.ps1` shows the whole of it on a desktop with real clicks: an older build is
installed, a newer one served from the same computer with a key made for the test, and the app updates itself;
then it is shown an installer with one byte changed, and a feed signed with another key. Its head says what
it needs.

## Tests

```
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1 test
```

runs the tests of everything the core is made of, and of the core itself (`Tests/DuxCoreTests`: commands in,
state and events out, against the real engine, without a window). `TEST_FILTER=DuxCoreTests` runs only those.
Set `TEST_TEMP` to a folder outside your home folder (the head of the script says why).

## The workflow

`.github/workflows/windows.yml` builds, tests, signs and releases on GitHub's own machines, with
`scripts/build-windows.ps1` and nothing else:

| when | what |
| --- | --- |
| pull request | build and test, x64 and ARM64: no secret, a read-only token, nothing is written |
| push to `main` | build and test |
| "Run workflow" on `main` | build and test, then build again from nothing and sign. The two installers are kept with the run for 14 days. Nothing is released. With the repository variable `WINDOWS_SIGN_ON_MAIN=true`, every push to `main` does this too. |
| tag `vX.Y.Z` | build, sign, and publish on the GitHub release of the tag (`release/publish-github-windows.sh`). No tests: the commit is one of `main` and was tested there. |

x64 runs on `windows-2022` (Visual Studio 2022). ARM64 runs on `windows-11-arm`, a machine of that kind, so
its tests run too. If that image stops working, put `windows-2022` in its place in the two lists of machines
in the workflow: ARM64 is then built on x64 as on a developer's machine, and its tests do not run (the run
says so in a warning).

The tests have 45 minutes there (build included). A test process that crashes or does not end fails the
run: the summary page says which process it was, where it crashed (for a library without symbols, the library
and the place in it) and which tests had no result (`scripts/windows-test-report.ps1`, which reads any saved
output of `swift test`); Windows' crash dump, when it wrote one, is kept with the run.

What is tested: `swift test`, that is the core and everything it is made of, on both architectures; then
the app's folder and the installer are built, unsigned. What is not tested there: the window itself.
`scripts/windows-ui` needs a desktop session and somebody who looks at the pictures. The installer is built,
not installed.

`llama-server` is built with `LLAMA_PORTABLE=1` there: for every processor of the architecture, not for the
runner's. On x64 that means a processor with AVX2.

A signed run has four jobs after the tests. `plan` says what the run makes and, for a tag, stops unless the
tag is `v` + `APP_VERSION` of `release/release.env`, `Windows/DUX/DUX.csproj` has the same `<Version>`, the
commit is on `main` and `release/notes/<version>.md` is there. `build` makes the app's folder for each
architecture from nothing (no cache), without any secret. `sign` takes the two folders, has Azure Trusted
Signing sign what `sign-list` names, makes the installers from the signed folders, has those signed, and runs
`verify-signed`; it compiles nothing. `release` (tags only) puts `DUX-<version>-windows-x64.msi`,
`DUX-<version>-windows-arm64.msi`, their copies `DUX-windows-x64.msi` and `DUX-windows-arm64.msi`, and
`dux-update-windows.json` on the release, the feed last, and reads them back by checksum. The installer's
fourth number is `APP_BUILD`.

The release is made if it is not there, not as the latest one. It is marked as the latest only when the
Mac's feed (`appcast-macos.xml`) is on it as well, because "latest" is one mark for both platforms; if the
Windows files arrive first, the macOS workflow marks it when it is done.

Set up once, by somebody who administers the repository:

1. The environment `windows-signing` (Settings > Environments), admitting the branch `main` and tags `v*`
   only, with required reviewers: each signing run then waits until one of them approves it.
2. The three secrets of Azure Trusted Signing, `AZURE_CODESIGN_TENANT_ID`, `AZURE_CODESIGN_CLIENT_ID` and
   `AZURE_CODESIGN_CLIENT_SECRET`, as secrets of that environment. (The organisation's secrets of the same
   names work as well once the repository is given access to them, but an organisation's secret can be read
   by any workflow of the repository, on any branch; a secret of the environment only by the signing job.)
   The account, the certificate profile and the endpoint are not secrets and are in the workflow.
3. The update key ("Updates", above, says how it is made): the public key in `release/release.env` as
   `WINDOWS_UPDATE_PUBLIC_KEY`, in a pull request, and the private key, the whole text of its PEM file, as the
   secret `WINDOWS_UPDATE_SIGNING_KEY` of the same environment
   (`gh secret set WINDOWS_UPDATE_SIGNING_KEY --env windows-signing --repo <owner>/<name> < <file>`). The
   signing job wants both or neither: with neither it says on the summary page that the apps do not update
   themselves and that the feed is not signed, and goes on; with only one of them it stops before it signs
   anything.
4. A rule that only maintainers may push tags `v*` (the macOS workflow needs the same one).
5. Last, the repository variable `WINDOWS_SIGNING_READY=true`
   (`gh variable set WINDOWS_SIGNING_READY --body true --repo <owner>/<name>`).

Until then a push to `main` is built and tested and that is all, "Run workflow" says in a notice that signing
is not set up, and a tag fails with that message instead of releasing. Before the first tag, run the workflow
once by hand on `main` and look at the signed installers it keeps.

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
