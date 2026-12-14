# Proves, on a Windows desktop, that DUX for Windows does what it is for: it starts the app (a folder as
# scripts\build-windows.ps1 app makes it, or an installed copy), works its window through UI Automation
# (drive.ps1, with the steps in steps\) and takes pictures of the window. Every step that waits for something
# fails when it does not come, so the script's exit status says whether everything worked.
#
#   powershell -ExecutionPolicy Bypass -File scripts\windows-ui\prove.ps1 [-App <folder of DUX.exe>] [-Shots <folder>] [-Ask] [-Only <numbers>]
#
#   -App     default: build\windows\DUX of this checkout
#   -Shots   where the pictures go. Default: build\windows\shots
#   -Ask     also asks a question (steps\5-ask.txt). It needs a model on this computer (the app's Ask mode offers
#            the download) and takes minutes on a computer without a graphics card
#   -Only    only these scenes, by the numbers their files begin with: -Only 7,9
#
# It has to run in a desktop session (not over ssh, not as a service): the window must be on a screen.
# It makes its own small data files in a temporary folder (or in the folder DUX_PROOF_DATA names) and removes
# them; it switches the system's setting for dark and light apps back and forth and leaves it at light.
param([string]$App = '', [string]$Shots = '', [switch]$Ask, [string[]]$Only = @())
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$root = Split-Path -Parent (Split-Path -Parent $here)
if (-not $App) { $App = Join-Path $root 'build\windows\DUX' }
if (-not $Shots) { $Shots = Join-Path $root 'build\windows\shots' }
$program = Join-Path $App 'DUX.exe'
$client = Join-Path $App 'duckdb.exe'
foreach ($file in @($program, $client)) { if (-not (Test-Path -LiteralPath $file)) { Write-Output "prove: $file is not there"; exit 2 } }
New-Item -ItemType Directory -Force -Path $Shots | Out-Null

# The data: six towns as CSV and as Parquet, and a database with them and five thousand orders.
# (DUX_PROOF_DATA names another folder for them: the pictures show its name in the editor.)
$data = if ($env:DUX_PROOF_DATA) { $env:DUX_PROOF_DATA } else { Join-Path ([IO.Path]::GetTempPath()) "dux-proof-$PID" }
New-Item -ItemType Directory -Force -Path $data | Out-Null
$slashed = $data.Replace('\', '/')
$utf8 = New-Object System.Text.UTF8Encoding $false
# (Letters outside ASCII are written by their numbers: Windows PowerShell reads a script without a mark as ANSI.)
[IO.File]::WriteAllText((Join-Path $data 'cities.csv'), "city,country,population,founded`nAmsterdam,Netherlands,921402,1275`nUtrecht,Netherlands,361924,1122`nK$([char]0xF6)ln,Germany,1084831,38`nM$([char]0xFC)nchen,Germany,1512491,1158`nLyon,France,522969,-43`nZ$([char]0xFC)rich,Switzerland,443037,15`n", $utf8)
[IO.File]::WriteAllText((Join-Path $data 'make.sql'), @"
COPY (FROM '$slashed/cities.csv') TO '$slashed/cities.parquet';
CREATE TABLE cities AS FROM '$slashed/cities.csv';
CREATE TABLE orders AS SELECT i AS id, ['Amsterdam', 'Utrecht', 'K$([char]0xF6)ln', 'M$([char]0xFC)nchen', 'Lyon', 'Z$([char]0xFC)rich'][1 + (i * i) % 6] AS city, round(10 + ((i * 7919) % 9000) / 100.0, 2) AS amount, DATE '2026-01-01' + (i % 300)::INT AS day FROM range(5000) t(i);
"@, $utf8)
& $client (Join-Path $data 'shop.duckdb') -f (Join-Path $data 'make.sql') | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Output 'prove: the data could not be made'; exit 2 }
# A script of 5,000 lines, for the editor: a table, and 4,999 queries on it.
$long = New-Object System.Text.StringBuilder
[void]$long.Append("CREATE TABLE numbers AS SELECT range AS n FROM range(100);`n")
for ($i = 1; $i -lt 5000; $i++) { [void]$long.Append("SELECT n, n * $i AS product, 'line $i' AS label FROM numbers WHERE n > $($i % 90); -- query $i`n") }
[IO.File]::WriteAllText((Join-Path $data 'long.sql'), $long.ToString(), $utf8)
# (The editor writes how long each keystroke took into this file: the text's length, its lines, the milliseconds
# of painting, and the milliseconds from the keystroke to the end of painting.)
$timing = Join-Path $data 'timing.txt'
$env:DUX_EDITOR_TIMING = $timing

$scenes = @(
  @{ steps = '1-sql.txt'; arguments = @() },
  @{ steps = '2-open-parquet.txt'; arguments = @((Join-Path $data 'cities.parquet')) },
  @{ steps = '3-open-database.txt'; arguments = @((Join-Path $data 'shop.duckdb')) },
  @{ steps = '4-terminal.txt'; arguments = @() },
  @{ steps = '6-real-input.txt'; arguments = @() },
  @{ steps = '7-editor.txt'; arguments = @() },
  @{ steps = '8-layout.txt'; arguments = @() },
  @{ steps = '9-long-script.txt'; arguments = @((Join-Path $data 'long.sql')) }
)
# Ask with answers played from a file (ask-script.json) in place of a model, and the sidebar. The window's own
# state (the sidebar's width, whether it is shown) is kept in the temporary folder for these, not in the person's.
$script = Join-Path $here 'ask-script.json'
$state = Join-Path $data 'state'
$bare = Join-Path $data 'bare'
New-Item -ItemType Directory -Force -Path $bare | Out-Null
$played = @{ DUX_ASK_SCRIPT = $script; DUX_WINDOW_STATE = $state }
$scenes += @(
  @{ steps = '10-ask-start.txt'; arguments = @(); environment = $played },
  @{ steps = '11-ask-conversation.txt'; arguments = @((Join-Path $data 'shop.duckdb')); environment = $played },
  @{ steps = '12-ask-queue.txt'; arguments = @((Join-Path $data 'shop.duckdb')); environment = $played },
  @{ steps = '13-sidebar.txt'; arguments = @((Join-Path $data 'shop.duckdb')); environment = $played },
  @{ steps = '14-sidebar-remembered.txt'; arguments = @((Join-Path $data 'shop.duckdb')); environment = $played },
  # (A folder for the app's own files with nothing in it: no model has been downloaded there.)
  @{ steps = '15-ask-models.txt'; arguments = @(); environment = @{ LOCALAPPDATA = $bare; DUX_WINDOW_STATE = $state } }
)
# What stands beside the editor's text: suggestions, signatures, the live preview, the cursor's ways, and a name
# dragged out of the sidebar (with a window state of its own: the sidebar is shown).
$scenes += @(
  @{ steps = '16-completion.txt'; arguments = @() },
  @{ steps = '17-signature-hover.txt'; arguments = @() },
  @{ steps = '18-live-preview.txt'; arguments = @() },
  @{ steps = '19-navigation.txt'; arguments = @() },
  @{ steps = '20-sidebar-drag.txt'; arguments = @((Join-Path $data 'shop.duckdb')); environment = @{ DUX_WINDOW_STATE = (Join-Path $data 'state-drag') } }
)
if ($Ask) { $scenes += @{ steps = '5-ask.txt'; arguments = @((Join-Path $data 'shop.duckdb')); environment = @{ DUX_WINDOW_STATE = $state } } }
# (Started with -File, PowerShell gives "7,9" as one word.)
$Only = @($Only | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
if ($Only.Count -gt 0) { $scenes = @($scenes | Where-Object { $Only -contains ($_.steps -split '-')[0] }) }
if ($scenes.Count -eq 0) { Write-Output 'prove: there is no such scene'; exit 2 }

$failed = @()
foreach ($scene in $scenes) {
  Write-Output "== $($scene.steps)"
  $steps = Join-Path $data $scene.steps
  [IO.File]::WriteAllText($steps, ([IO.File]::ReadAllText((Join-Path $here "steps\$($scene.steps)"), $utf8)).Replace('{data}', $slashed), $utf8)
  # (What a scene sets in the environment is the app's alone: it is taken back after the start.)
  $set = if ($scene.environment) { $scene.environment } else { @{} }
  foreach ($name in $set.Keys) { [Environment]::SetEnvironmentVariable($name, $set[$name], 'Process') }
  $started = if ($scene.arguments.Count -gt 0) { Start-Process -FilePath $program -ArgumentList ($scene.arguments | ForEach-Object { '"' + $_ + '"' }) -PassThru } else { Start-Process -FilePath $program -PassThru }
  foreach ($name in $set.Keys) { [Environment]::SetEnvironmentVariable($name, $null, 'Process') }
  Start-Sleep -Seconds 4
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'drive.ps1') $steps $Shots
  if ($LASTEXITCODE -ne 0) { $failed += $scene.steps }
  # The window is closed the way a person closes it; a copy that does not go within a while is ended.
  if (-not $started.HasExited) { $started.CloseMainWindow() | Out-Null; if (-not $started.WaitForExit(8000)) { Stop-Process -Id $started.Id -Force -ErrorAction SilentlyContinue } }
  Start-Sleep -Seconds 1
}
# Typing in the long script: half of the keystrokes were on screen within this many milliseconds, and the slowest.
$long = @($scenes | Where-Object { $_.steps -like '9-*' }).Count -gt 0
if ($long -and (Test-Path -LiteralPath $timing)) {
  $took = @(Get-Content -LiteralPath $timing | ForEach-Object { $f = $_ -split "`t"; if ([int]$f[1] -ge 5000) { [double]::Parse($f[3], [Globalization.CultureInfo]::InvariantCulture) } } | Sort-Object)
  if ($took.Count -gt 0) {
    $median = $took[[int]($took.Count / 2)]
    Write-Output ("prove: typing in 5,000 lines: {0} keystrokes, median {1:N1} ms, slowest {2:N1} ms" -f $took.Count, $median, $took[-1])
    if ($median -gt 50) { $failed += 'typing in a long script is slow' }
  } else { $failed += 'no keystroke in the long script was timed' }
} elseif ($long) { $failed += 'no keystroke in the long script was timed' }
Remove-Item -Recurse -Force -LiteralPath $data -ErrorAction SilentlyContinue
if ($failed.Count -gt 0) { Write-Output "prove: FAILED: $($failed -join ', ')"; exit 1 }
Write-Output "prove: everything worked; the pictures are in $Shots"
