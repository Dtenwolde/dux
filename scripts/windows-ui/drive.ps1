# Drives the window of DUX for Windows from outside, the way a person's hands and eyes would be stood in for
# by a program: it finds the app's window on the desktop and works it through the interface screen readers use
# (UI Automation): it chooses a mode, puts text into the editor, presses buttons, types into the terminal, waits
# for what the window then says, and takes pictures of the window.
#
#   powershell -ExecutionPolicy Bypass -File drive.ps1 <steps file> [<folder for the pictures>]
#
# It has to run in the desktop session the app is in. The steps file has one step a line:
#
#   size <width> <height>            the window's size in pixels (it may be larger than the screen)
#   mode <Ask|SQL|Terminal>          chooses a mode in the title bar's switch
#   set <id> <text>                  the text of a text box (\n is a line break)
#   click <id>                       presses a button, or flips a switch
#   press <name>                     presses a button by what it says (a dialog's)
#   focus <id>                       puts the keyboard there
#   keys <text>                      types, as the keyboard would (SendKeys' notation: {ENTER}, ^c, ...)
#   wait <id> <seconds> <regex>      until the element's text matches; fails after the seconds
#   text <id>                        prints the element's text
#   rows <id> [<count>]              prints the first rows of a grid
#   theme <dark|light>               the system's setting for apps, which the window follows
#   shot <name>                      a picture of the window: <folder>\<name>.png
#   screenshot <name>                a picture of the window as it is on the screen, with a menu that is open over it
#                                    (a menu is a window of its own, which `shot` does not see). The window must
#                                    be on the screen whole
#   sleep <milliseconds>
#   clickat <id>                     a real click: the pointer is moved to the element's middle and the left button
#                                    pressed and let go, as the system sees a mouse do it (SendInput)
#   type <text>                      real key strokes, one for each character, to whatever has the keyboard
#   key <Enter|Tab|Up|Down|Escape|Back>   one real key stroke
#   focused <id>                     fails unless the element, or something inside it, has the keyboard
#   absent <id>                      fails if there is such an element on screen
#   toggled <id> <on|off>            fails unless the switch, or the ticked menu item, is so
#   gone <seconds>                   until the app has ended (it was told to: an update is being installed)
#   attach <seconds>                 until another copy of the app has a window, and goes on with that one
#
# The ids are the window's own (Windows/DUX/MainWindow.xaml): Mode.Ask, Mode.SQL, Mode.Terminal; Sql.Editor,
# Sql.Run, Sql.ChartToggle, Sql.Status, Sql.Grid, Sql.Chart, Sql.Message, Sql.Error; Ask.Input, Ask.Send,
# Ask.Progress, Ask.Conversation, Ask.ResultTitle, Ask.Grid, Ask.ChartToggle, Ask.Chart; Terminal.Screen, Terminal.Banner.
# App.More, and in its menu Update.Check, Update.Automatic, Update.Off, Update.Version; in the dialog of an update
# Update.Text, Update.Notes, Update.Status, Update.Problem, and its buttons PrimaryButton, SecondaryButton, CloseButton.
# Exits 0 when every step did what it says, 1 otherwise (the step is named).
param([Parameter(Mandatory = $true)][string]$Steps, [string]$Shots = '.')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type @'
using System; using System.Text; using System.Runtime.InteropServices; using System.Collections.Generic;
public static class Drive {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetDlgCtrlID(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, StringBuilder l);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public long a; public long b; public long c; public long d; }
  [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint n, byte[] inputs, int size);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attribute, out RECT r, int size);
  static byte[] Mouse(uint flags) { var b = new byte[40]; BitConverter.GetBytes((uint)0).CopyTo(b, 0); BitConverter.GetBytes(flags).CopyTo(b, 20); return b; }
  static byte[] Key(ushort vk, ushort scan, uint flags) { var b = new byte[40]; BitConverter.GetBytes((uint)1).CopyTo(b, 0); BitConverter.GetBytes(vk).CopyTo(b, 8); BitConverter.GetBytes(scan).CopyTo(b, 10); BitConverter.GetBytes(flags).CopyTo(b, 12); return b; }
  // (The pointer arrives the way a hand moves it: a control that has not seen it come in does not take its first press.)
  public static void Click(int x, int y) {
    SetCursorPos(x - 4, y);
    for (int i = 0; i < 4; i++) { var move = Mouse(0x0001); BitConverter.GetBytes(1).CopyTo(move, 8); SendInput(1, move, 40); System.Threading.Thread.Sleep(30); }
    SetCursorPos(x, y); System.Threading.Thread.Sleep(120); SendInput(1, Mouse(0x0002), 40); System.Threading.Thread.Sleep(60); SendInput(1, Mouse(0x0004), 40); }
  public static void Char(char c) { SendInput(1, Key(0, c, 0x0004), 40); SendInput(1, Key(0, c, 0x0004 | 0x0002), 40); }
  public static void Stroke(ushort vk) { SendInput(1, Key(vk, 0, 0), 40); SendInput(1, Key(vk, 0, 0x0002), 40); }
  public static IntPtr MainWindow(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); var c = new StringBuilder(64); GetClassName(h, c, 64);
      if (p == pid && IsWindowVisible(h) && c.ToString() == "WinUIDesktopWin32WindowClass") { found = h; return false; } return true; }, IntPtr.Zero);
    return found;
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, string l, uint flags, uint timeout, out IntPtr result);
}
'@
[Drive]::SetProcessDPIAware() | Out-Null
$process = Get-Process -Name DUX -ErrorAction SilentlyContinue | Sort-Object StartTime | Select-Object -Last 1
if (-not $process) { Write-Output 'failed: DUX is not running'; exit 1 }
$main = [IntPtr]::Zero
for ($i = 0; $i -lt 100 -and $main -eq [IntPtr]::Zero; $i++) { $main = [Drive]::MainWindow([uint32]$process.Id); if ($main -eq [IntPtr]::Zero) { Start-Sleep -Milliseconds 200 } }
if ($main -eq [IntPtr]::Zero) { Write-Output 'failed: DUX has no window'; exit 1 }
New-Item -ItemType Directory -Force $Shots | Out-Null

$root = [System.Windows.Automation.AutomationElement]::FromHandle($main)
# An element of the window by its id; or of a menu of the app, which is a window of its own beside the app's.
function Find([string]$id) {
  $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, $id)
  $found = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
  if ($found) { return $found }
  $ours = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $process.Id)
  foreach ($window in [System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $ours)) {
    $found = $window.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
    if ($found) { return $found }
  }
  return $null
}
function Element([string]$id) {
  for ($i = 0; $i -lt 40; $i++) {
    $found = Find $id
    if ($found) { return $found }
    Start-Sleep -Milliseconds 250
  }
  throw "there is no element $id on screen"
}
function Said($element) {
  $pattern = $null
  if ($element.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$pattern)) { return $pattern.Current.Value }
  $name = $element.Current.Name
  if ($name) { return $name }
  # (A panel says what its parts say.)
  $parts = $element.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) | ForEach-Object { $_.Current.Name } | Where-Object { $_ }
  return ($parts -join "`n")
}
function Unescape([string]$text) { $text.Replace('\n', "`r").Replace('\r', "`r") }
Add-Type -AssemblyName System.Windows.Forms

$failed = $false
foreach ($line in Get-Content -LiteralPath $Steps -Encoding UTF8) {
  $line = $line.Trim()
  if ($line -eq '' -or $line.StartsWith('#')) { continue }
  $word, $rest = $line -split ' ', 2
  try {
    switch ($word) {
      'size' { $w, $h = $rest -split ' '; [Drive]::SetWindowPos($main, [IntPtr]::Zero, 0, 0, [int]$w, [int]$h, 0x0004) | Out-Null; Start-Sleep -Milliseconds 600 }
      'mode' {
        $item = Element "Mode.$rest"
        $item.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
        Start-Sleep -Milliseconds 600
      }
      'set' { $id, $text = $rest -split ' ', 2; (Element $id).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue((Unescape $text)); Start-Sleep -Milliseconds 200 }
      'click' {
        $element = Element $rest; $pattern = $null
        if ($element.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) { $pattern.Invoke() }
        elseif ($element.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$pattern)) { $pattern.Toggle() }
        else { throw "$rest cannot be pressed" }
        Start-Sleep -Milliseconds 200
      }
      'press' {
        # A button by what it says (the buttons of a dialog have no ids of ours).
        $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $rest)
        $button = $null
        for ($i = 0; $i -lt 20 -and -not $button; $i++) { $button = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition); if (-not $button) { Start-Sleep -Milliseconds 250 } }
        if (-not $button) { throw "there is no button '$rest'" }
        $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep -Milliseconds 600
      }
      'focus' { [Drive]::SetForegroundWindow($main) | Out-Null; (Element $rest).SetFocus(); Start-Sleep -Milliseconds 300 }
      'keys' { [Drive]::SetForegroundWindow($main) | Out-Null; [System.Windows.Forms.SendKeys]::SendWait($rest); Start-Sleep -Milliseconds 300 }
      'wait' {
        $id, $seconds, $pattern = $rest -split ' ', 3
        $until = (Get-Date).AddSeconds([double]$seconds); $seen = ''
        while ($true) {
          try { $seen = Said (Element $id) } catch { $seen = '' }
          if ($seen -match $pattern) { break }
          if ((Get-Date) -gt $until) { throw "after $seconds s $id does not match '$pattern'; it says: $seen" }
          Start-Sleep -Milliseconds 300
        }
        Write-Output "ok: $id matches '$pattern'"
      }
      'text' { Write-Output ("text ${rest}: " + (Said (Element $rest))) }
      'rows' {
        $id, $count = $rest -split ' '; if (-not $count) { $count = 5 }
        $items = (Element $id).FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.ControlType.ProgrammaticName -match 'ListItem|DataItem' }
        $n = 0
        foreach ($item in $items) { if ($n -ge [int]$count) { break }; Write-Output ("row: " + $item.Current.Name); $n++ }
        if ($n -eq 0) { throw "grid $id shows no rows" }
      }
      'theme' {
        $light = if ($rest -eq 'dark') { 0 } else { 1 }
        $personalize = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
        New-Item -Force $personalize | Out-Null
        Set-ItemProperty $personalize AppsUseLightTheme $light -Type DWord
        Set-ItemProperty $personalize SystemUsesLightTheme $light -Type DWord
        $result = [IntPtr]::Zero
        [Drive]::SendMessageTimeout([IntPtr]0xffff, 0x001A, [IntPtr]::Zero, 'ImmersiveColorSet', 2, 2000, [ref]$result) | Out-Null
        Start-Sleep -Milliseconds 1500
      }
      'shot' {
        Start-Sleep -Milliseconds 400
        $r = New-Object Drive+RECT; [Drive]::GetWindowRect($main, [ref]$r) | Out-Null
        $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
        $g = [System.Drawing.Graphics]::FromImage($bmp); $dc = $g.GetHdc()
        $done = [Drive]::PrintWindow($main, $dc, 2)
        $g.ReleaseHdc($dc); $g.Dispose()
        $file = Join-Path $Shots "$rest.png"
        $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
        if (-not $done) { throw "no picture of the window" }
        Write-Output "shot: $file"
      }
      'screenshot' {
        Start-Sleep -Milliseconds 500
        # (The window as it is seen: without the margin around it that takes the pointer for resizing.)
        $r = New-Object Drive+RECT
        if ([Drive]::DwmGetWindowAttribute($main, 9, [ref]$r, 16) -ne 0) { [Drive]::GetWindowRect($main, [ref]$r) | Out-Null }
        $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
        $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $g.Dispose()
        $file = Join-Path $Shots "$rest.png"
        $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
        Write-Output "shot: $file"
      }
      'sleep' { Start-Sleep -Milliseconds ([int]$rest) }
      'clickat' {
        # (A menu is a window of its own, in front of the app's: bringing the app's window forward while one is
        # open takes the next click away from it.)
        $element = Element $rest
        $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, $rest)
        if ($root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)) { [Drive]::SetForegroundWindow($main) | Out-Null }
        $box = $element.Current.BoundingRectangle
        [Drive]::Click([int]($box.X + $box.Width / 2), [int]($box.Y + [Math]::Min($box.Height / 2, 120)))
        Start-Sleep -Milliseconds 500
      }
      'type' { foreach ($c in $rest.ToCharArray()) { [Drive]::Char($c); Start-Sleep -Milliseconds 25 }; Start-Sleep -Milliseconds 300 }
      'key' {
        $codes = @{ Enter = 0x0D; Tab = 0x09; Up = 0x26; Down = 0x28; Escape = 0x1B; Back = 0x08 }
        if (-not $codes.ContainsKey($rest)) { throw "unknown key '$rest'" }
        [Drive]::Stroke([uint16]$codes[$rest]); Start-Sleep -Milliseconds 300
      }
      'focused' {
        $has = [System.Windows.Automation.AutomationElement]::FocusedElement
        $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
        $found = $false; $names = @()
        for ($e = $has; $e -and -not $found; $e = $walker.GetParent($e)) { $names += $e.Current.AutomationId; if ($e.Current.AutomationId -eq $rest) { $found = $true } }
        if (-not $found) { throw "the keyboard is not in $rest; it is in: $($names -join ' < ')" }
        Write-Output "ok: the keyboard is in $rest"
      }
      'absent' {
        if (Find $rest) { throw "$rest is on screen" }
        Write-Output "ok: there is no $rest"
      }
      'toggled' {
        $id, $wanted = $rest -split ' '
        $state = (Element $id).GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Current.ToggleState
        if (($state -eq 'On') -ne ($wanted -eq 'on')) { throw "$id is $state" }
        Write-Output "ok: $id is $wanted"
      }
      'gone' {
        if (-not $process.WaitForExit([int]$rest * 1000)) { throw "after $rest s the app is still running" }
        Write-Output 'ok: the app has ended'
      }
      'attach' {
        $before = $process.Id; $until = (Get-Date).AddSeconds([double]$rest); $main = [IntPtr]::Zero
        while ($main -eq [IntPtr]::Zero) {
          $next = Get-Process -Name DUX -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $before } | Sort-Object StartTime | Select-Object -Last 1
          if ($next) { $main = [Drive]::MainWindow([uint32]$next.Id) }
          if ($main -eq [IntPtr]::Zero) { if ((Get-Date) -gt $until) { throw "after $rest s no other copy of the app has a window" }; Start-Sleep -Milliseconds 500 }
        }
        $process = $next
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($main)
        Start-Sleep -Seconds 3
        Write-Output "ok: going on with $($process.Path)"
      }
      default { throw "unknown step '$word'" }
    }
  } catch {
    Write-Output "failed: $line : $($_.Exception.Message)"
    # What the window looked like when the step failed: <folder>\failed.png.
    try {
      $r = New-Object Drive+RECT; [Drive]::GetWindowRect($main, [ref]$r) | Out-Null
      $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
      $g = [System.Drawing.Graphics]::FromImage($bmp); $dc = $g.GetHdc()
      [Drive]::PrintWindow($main, $dc, 2) | Out-Null
      $g.ReleaseHdc($dc); $g.Dispose()
      $bmp.Save((Join-Path $Shots 'failed.png'), [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    } catch { }
    $failed = $true
    break
  }
}
if ($failed) { exit 1 }
Write-Output 'all steps done'
