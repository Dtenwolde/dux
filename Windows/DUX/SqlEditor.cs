// The SQL editor. The text itself is in the system's own text box, so typing, the input methods of every
// language, selection, the clipboard, undo, the context menu and what a screen reader reads are the system's.
// What the box cannot do is drawn around it: its own letters are left unpainted and painted here instead, in
// the colours of their tokens, exactly where the box has them (it is asked where each line stands); beside them
// the line numbers, the marks of statements that were run, the line the cursor is in, and the place of an error.
// What a key means beyond typing (the indent of a new line, a bracket's partner, formatting) is the core's
// answer (Sources/DuxCore/Editing.swift), which has the Mac editor's rules.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using Microsoft.UI;
using Microsoft.UI.Input;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.Foundation;
using Windows.System;
using Windows.UI;

namespace Dux;

internal sealed class SqlEditor : UserControl
{
    public readonly TextBox Box = new();
    private readonly Grid root = new();
    private readonly Canvas gutter = new(), under = new(), over = new();
    private readonly Grid area = new();
    private readonly Rectangle lineBand = new(), statementBar = new() { RadiusX = 1.25, RadiusY = 1.25, Width = 2.5 };
    private readonly Rectangle bracketA = new(), bracketB = new();
    private readonly Polyline squiggle = new() { StrokeThickness = 1.1 };
    private readonly Border errorNote = new() { CornerRadius = new CornerRadius(4), Padding = new Thickness(6, 1, 6, 2), Visibility = Visibility.Collapsed };
    private readonly TextBlock errorText = new() { TextTrimming = TextTrimming.CharacterEllipsis };
    private readonly TextBlock paintSummary = new() { Opacity = 0, Width = 1, Height = 1, IsHitTestVisible = false };
    private readonly TextBlock markSummary = new() { Opacity = 0, Width = 1, Height = 1, IsHitTestVisible = false };
    private readonly FindBar find;
    private ScrollViewer? scroller;

    private string text = "", tab = "";
    private int[] starts = { 0 };
    private bool setting, composing, undoKey, painting, queued, contentRelative, highContrast, dark;
    private bool? wasHighContrast;
    private UIElement? textView, presenter;
    private Point shift;
    private string origin = "", typedNow = "";
    private double top0 = double.NaN, ownAdvance, lineHeight, coreTook, handlerTook;
    private int fontSize = 14;
    private Brush[] roleBrushes = Array.Empty<Brush>();
    private Brush foreground = new SolidColorBrush(Colors.Black), errorBrush = new SolidColorBrush(Colors.Red), dimBrush = new SolidColorBrush(Colors.Gray);
    private Color keywordColor, foregroundColor, errorColor;
    private Brush selectedBrush = new SolidColorBrush(Colors.White);
    private readonly Dictionary<int, LineVisual> lines = new();
    private readonly Dictionary<int, TextBlock> numbers = new();
    private readonly List<FrameworkElement> marks = new();
    private long changedAt;
    private readonly string? timingFile = Environment.GetEnvironmentVariable("DUX_EDITOR_TIMING");
    private static readonly FontFamily Mono = new("Cascadia Mono, Cascadia Code, Consolas");
    private const double GutterMarks = 18, Pad = 10;

    public event Action? Changed;
    public string AutoFormat = "asYouType";

    private sealed class LineVisual { public Canvas Panel = new(); public string Key = ""; }

    public SqlEditor()
    {
        find = new FindBar(this);
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        gutter.Width = 48;
        root.Children.Add(gutter);
        Grid.SetColumn(area, 1);
        root.Children.Add(area);
        Content = root;

        Box.AcceptsReturn = true;
        Box.TextWrapping = TextWrapping.NoWrap;
        Box.IsSpellCheckEnabled = false;
        Box.IsTextPredictionEnabled = false;
        Box.FontFamily = Mono;
        Box.BorderThickness = new Thickness(0);
        Box.CornerRadius = new CornerRadius(0);
        Box.Padding = new Thickness(Pad, Pad, Pad, Pad);
        Box.PlaceholderText = "Write SQL here";
        ScrollViewer.SetVerticalScrollBarVisibility(Box, ScrollBarVisibility.Auto);
        ScrollViewer.SetHorizontalScrollBarVisibility(Box, ScrollBarVisibility.Auto);
        AutomationProperties.SetAutomationId(Box, "Sql.Editor");
        AutomationProperties.SetName(Box, "SQL editor");
        var clear = new SolidColorBrush(Colors.Transparent);
        foreach (var key in new[] { "TextControlBackground", "TextControlBackgroundPointerOver", "TextControlBackgroundFocused", "TextControlBackgroundDisabled",
                                    "TextControlBorderBrush", "TextControlBorderBrushPointerOver", "TextControlBorderBrushFocused" })
            Box.Resources[key] = clear;

        foreach (var shape in new FrameworkElement[] { lineBand, bracketA, bracketB }) { shape.Visibility = Visibility.Collapsed; under.Children.Add(shape); }
        under.IsHitTestVisible = false;
        // (Only the error's note takes the pointer, for its tool tip; the letters painted here let it through to the box.)
        squiggle.IsHitTestVisible = false;
        squiggle.Visibility = Visibility.Collapsed;
        errorNote.Child = errorText;
        AutomationProperties.SetAutomationId(errorText, "Sql.EditorError");
        over.Children.Add(squiggle);
        over.Children.Add(errorNote);
        AutomationProperties.SetAutomationId(paintSummary, "Sql.EditorPaint");
        AutomationProperties.SetAutomationId(markSummary, "Sql.RunMarks");
        gutter.Children.Add(statementBar);
        gutter.Children.Add(paintSummary);
        gutter.Children.Add(markSummary);
        statementBar.Visibility = Visibility.Collapsed;
        area.Children.Add(under);
        area.Children.Add(Box);
        area.Children.Add(over);
        area.Children.Add(find);
        area.SizeChanged += (_, e) =>
        {
            area.Clip = new RectangleGeometry { Rect = new Rect(0, 0, e.NewSize.Width, e.NewSize.Height) };
            Queue();
        };
        gutter.SizeChanged += (_, e) => gutter.Clip = new RectangleGeometry { Rect = new Rect(0, 0, e.NewSize.Width, e.NewSize.Height) };

        Box.Loaded += (_, _) =>
        {
            scroller = Descendant<ScrollViewer>(Box);
            if (scroller != null)
            {
                scroller.ViewChanged += (_, _) => Paint();
                // (Where the box says a letter is, is counted from its text's own corner: inside its padding.)
                presenter = Descendant<ScrollContentPresenter>(scroller);
                if (presenter != null && VisualTreeHelper.GetChildrenCount(presenter) > 0) textView = VisualTreeHelper.GetChild(presenter, 0) as UIElement;
            }
            Theme();
        };
        Box.BeforeTextChanging += OnBeforeTextChanging;
        Box.TextChanging += OnTextChanging;
        Box.SelectionChanged += (_, _) => OnSelectionChanged();
        Box.PreviewKeyDown += OnKey;
        Box.TextCompositionStarted += (_, _) => composing = true;
        Box.TextCompositionEnded += (_, _) => composing = false;
        Box.Paste += OnPaste;
        Box.GotFocus += (_, _) => Queue();
        Box.LostFocus += (_, _) => Queue();
        ActualThemeChanged += (_, _) => Theme();
    }

    private static T? Descendant<T>(DependencyObject parent) where T : DependencyObject
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            if (child is T found) return found;
            if (Descendant<T>(child) is T deeper) return deeper;
        }
        return null;
    }

    // MARK: the look

    private static Color Hex(string value) => Color.FromArgb(255, Convert.ToByte(value.Substring(1, 2), 16), Convert.ToByte(value.Substring(3, 2), 16), Convert.ToByte(value.Substring(5, 2), 16));
    private static SolidColorBrush Tint(Color color, double alpha) => new(Color.FromArgb((byte)Math.Round(alpha * 255), color.R, color.G, color.B));

    /// <summary>The colours of the system's theme: the design manual's palette in light and dark, the system's own in high contrast.</summary>
    private void Theme()
    {
        dark = ActualTheme == ElementTheme.Dark;
        try { highContrast = new Windows.UI.ViewManagement.AccessibilitySettings().HighContrast; } catch (Exception) { highContrast = false; }
        var palette = Core.Call("editorPalette", ("dark", dark));
        var roles = palette.Part("roles")!.Value.EnumerateArray().Select(r => Hex(r.GetString()!)).ToArray();
        foregroundColor = Hex(palette.Text("foreground"));
        errorColor = Hex(palette.Text("error"));
        keywordColor = roles[1];
        var clear = new SolidColorBrush(Colors.Transparent);
        if (highContrast)
        {
            // The system's colours and nothing else: the box paints its own letters.
            foreach (var key in new[] { "TextControlForeground", "TextControlForegroundPointerOver", "TextControlForegroundFocused" }) Box.Resources.Remove(key);
            Box.ClearValue(Control.ForegroundProperty);
            root.ClearValue(Panel.BackgroundProperty);
            foregroundColor = new Windows.UI.ViewManagement.UISettings().UIElementColor(Windows.UI.ViewManagement.UIElementType.WindowText);
            errorColor = foregroundColor;
            keywordColor = foregroundColor;
            foreground = new SolidColorBrush(foregroundColor);
            dimBrush = foreground;
            errorBrush = foreground;
            roleBrushes = Array.Empty<Brush>();
        }
        else
        {
            foreach (var key in new[] { "TextControlForeground", "TextControlForegroundPointerOver", "TextControlForegroundFocused" }) Box.Resources[key] = clear;
            Box.Foreground = clear;
            root.Background = new SolidColorBrush(Hex(palette.Text("background")));
            foreground = new SolidColorBrush(foregroundColor);
            dimBrush = Tint(roles[4], 0.85);
            errorBrush = new SolidColorBrush(errorColor);
            roleBrushes = roles.Select(c => (Brush)new SolidColorBrush(c)).ToArray();
            // Without the keyboard the selection is grey, and the letters on it keep their colours.
            Box.SelectionHighlightColorWhenNotFocused = new SolidColorBrush(dark ? Color.FromArgb(255, 0x45, 0x45, 0x45) : Color.FromArgb(255, 0xD0, 0xD0, 0xD0));
        }
        if (highContrast != wasHighContrast)
        {
            // (The box takes its colours when its state changes: it is told to look again, and keeps the keyboard.)
            wasHighContrast = highContrast;
            var had = Box.FocusState != FocusState.Unfocused;
            var style = Box.RequestedTheme;
            Box.RequestedTheme = dark ? ElementTheme.Light : ElementTheme.Dark;
            Box.RequestedTheme = style;
            if (had) Box.Focus(FocusState.Programmatic);
        }
        lineBand.Fill = Tint(foregroundColor, dark ? 0.07 : 0.05);
        bracketA.Fill = bracketB.Fill = Tint(foregroundColor, dark ? 0.22 : 0.14);
        statementBar.Fill = Tint(keywordColor, dark ? 0.75 : 0.6);
        squiggle.Stroke = errorBrush;
        errorText.Foreground = errorBrush;
        errorNote.Background = highContrast ? null : Tint(errorColor, dark ? 0.16 : 0.10);
        ClearVisuals();
        Queue();
    }

    private void ClearVisuals()
    {
        foreach (var line in lines.Values) over.Children.Remove(line.Panel);
        lines.Clear();
        foreach (var number in numbers.Values) gutter.Children.Remove(number);
        numbers.Clear();
    }

    /// <summary>What the core says about the editor: the settings.</summary>
    public void Settings(JsonElement editor)
    {
        AutoFormat = editor.Text("autoFormat");
        // (Something changed in the core: which statements were run, where an error is.)
        Queue();
        var size = editor.Number("fontSize");
        if (size > 0 && size != fontSize || double.IsNaN(Box.FontSize) || Box.FontSize != fontSize)
        {
            if (size > 0) fontSize = size;
            Box.FontSize = fontSize;
            errorText.FontSize = Math.Max(10, fontSize - 2);
            ownAdvance = 0;
            top0 = double.NaN;
            lineHeight = 0;
            ClearVisuals();
            Queue();
        }
    }

    // MARK: the text

    private static string Lines(string value) => value.IndexOf('\n') < 0 ? value.Replace('\r', '\n') : value.Replace("\r\n", "\n").Replace('\r', '\n');

    /// <summary>Another tab, or text that was changed behind the editor (a file opened into the tab).</summary>
    public void Show(string id, string value)
    {
        if (id == tab && value == Lines(text)) return;
        tab = id;
        setting = true;
        try
        {
            Box.Text = value.Replace('\n', '\r');
            Took(Box.Text);
        }
        finally { setting = false; }
        Queue();
    }

    private void Took(string now)
    {
        text = now;
        var list = new List<int> { 0 };
        for (var i = 0; i < now.Length; i++) if (now[i] == '\r' || now[i] == '\n') list.Add(i + 1);
        starts = list.ToArray();
    }

    private (string Key, object? Value)[] Selection() => new (string, object?)[] { ("start", Box.SelectionStart), ("length", Box.SelectionLength) };

    private void OnBeforeTextChanging(TextBox sender, TextBoxBeforeTextChangingEventArgs args)
    {
        if (setting || composing || origin.Length > 0) return;
        // One character typed where the cursor or the selection is: a bracket or a quote may bring its partner.
        int start = Box.SelectionStart, length = Box.SelectionLength;
        var now = args.NewText;
        if (now.Length != text.Length - length + 1 || start >= now.Length) return;
        var typed = now[start];
        if ("()[]{}'\"".IndexOf(typed) < 0) return;
        if (string.CompareOrdinal(now, 0, text, 0, start) != 0 || string.CompareOrdinal(now, start + 1, text, start + length, text.Length - start - length) != 0) return;
        var answer = Core.Call("pair", ("typed", typed.ToString()), ("start", start), ("length", length));
        if (answer.Part("edit") is not JsonElement edit) return;
        args.Cancel = true;
        DispatcherQueue.TryEnqueue(() => Apply(edit, "typed", typed.ToString()));
    }

    private void OnTextChanging(TextBox sender, TextBoxTextChangingEventArgs args)
    {
        if (setting) return;
        var now = Box.Text;
        if (now == text) return;
        if (now.IndexOf('\n') >= 0)
        {
            // (Line breaks are one character each in the box, as they are for the core.)
            var place = Box.SelectionStart;
            var before = now.Substring(0, Math.Min(place, now.Length));
            setting = true;
            now = now.Replace("\r\n", "\r").Replace('\n', '\r');
            Box.Text = now;
            Box.Select(Math.Min(now.Length, place - (before.Length - before.Replace("\r\n", "\r").Length)), 0);
            setting = false;
        }
        changedAt = Stopwatch.GetTimestamp();
        // What is told is the change, without what stayed before and after it: a long script is not sent whole for one letter.
        int shortest = Math.Min(text.Length, now.Length), same = 0, tail = 0;
        while (same < shortest && text[same] == now[same]) same++;
        while (tail < shortest - same && text[text.Length - 1 - tail] == now[now.Length - 1 - tail]) tail++;
        int removed = text.Length - same - tail;
        var inserted = now.Substring(same, now.Length - same - tail);
        Took(now);
        var how = origin.Length > 0 ? origin : composing ? "formatter" : undoKey || Box.CanRedo ? "undone" : "";
        undoKey = false;
        var called = Stopwatch.GetTimestamp();
        var answer = Core.Call("edit", ("at", same), ("removed", removed), ("inserted", inserted), ("size", now.Length), ("start", Box.SelectionStart), ("length", Box.SelectionLength), ("origin", how), ("typed", typedNow));
        if (answer.Part("resend") != null)
            answer = Core.Call("edit", ("text", now), ("start", Box.SelectionStart), ("length", Box.SelectionLength), ("origin", how), ("typed", typedNow));
        coreTook = (Stopwatch.GetTimestamp() - called) * 1000.0 / Stopwatch.Frequency;
        handlerTook = (Stopwatch.GetTimestamp() - changedAt) * 1000.0 / Stopwatch.Frequency;
        if (answer.Part("edit") is JsonElement edit) DispatcherQueue.TryEnqueue(() => { if (Box.Text == now) Apply(edit, "formatter", ""); });
        Changed?.Invoke();
        Queue();
    }

    /// <summary>A change of the core's, made in the box as one step that Undo takes back.</summary>
    private void Apply(JsonElement edit, string how, string typed)
    {
        int start = edit.Number("start"), length = edit.Number("length");
        var replacement = edit.Text("text").Replace('\n', '\r');
        if (start < 0 || start + length > text.Length) return;
        origin = how;
        typedNow = typed;
        try
        {
            if (length > 0 || replacement.Length > 0)
            {
                Box.Select(start, length);
                Box.SelectedText = replacement;
            }
            Box.Select(Math.Min(edit.Number("selStart"), Box.Text.Length), edit.Number("selLength"));
        }
        finally { origin = ""; typedNow = ""; }
        Queue();
    }

    private void OnSelectionChanged()
    {
        if (!setting && origin.Length == 0 && !composing && Box.Text == text)
        {
            var answer = Core.Call("caret", Selection());
            if (answer.Part("edit") is JsonElement edit) { var now = text; DispatcherQueue.TryEnqueue(() => { if (Box.Text == now) Apply(edit, "formatter", ""); }); }
        }
        Queue();
    }

    private void OnPaste(object sender, TextControlPasteEventArgs e) { undoKey = false; }

    // MARK: keys and commands

    private static bool Down(VirtualKey key) => InputKeyboardSource.GetKeyStateForCurrentThread(key).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);

    private bool KeyEdit(string key)
    {
        var answer = Core.Call("editorKey", Selection().Append(("key", (object?)key)).ToArray());
        if (answer.Part("edit") is not JsonElement edit) return false;
        Apply(edit, key == "backspace" ? "deleted" : "command", "");
        return true;
    }

    private void OnKey(object sender, KeyRoutedEventArgs e)
    {
        if (composing) return;
        bool control = Down(VirtualKey.Control), shift = Down(VirtualKey.Shift), alt = Down(VirtualKey.Menu);
        if (control && alt) return;         // AltGr: a character
        switch (e.Key)
        {
            case VirtualKey.Enter when control: e.Handled = true; Run(shift); break;
            case VirtualKey.F5 when !control && !alt: e.Handled = true; Run(shift); break;
            case VirtualKey.Enter when !alt && !shift: e.Handled = KeyEdit("newline"); break;
            case VirtualKey.Tab when !control && !alt: e.Handled = true; KeyEdit(shift ? "outdent" : "indent"); break;
            case VirtualKey.Back when !control && !alt && !shift: e.Handled = KeyEdit("backspace"); break;
            case (VirtualKey)191 when control && !shift: e.Handled = true; KeyEdit("comment"); break;          // Ctrl+/
            case VirtualKey.Divide when control: e.Handled = true; KeyEdit("comment"); break;
            case VirtualKey.F when control && shift: e.Handled = true; Format(false); break;
            case VirtualKey.F when alt && shift: e.Handled = true; Format(true); break;
            case VirtualKey.F when control: e.Handled = true; find.Open(false); break;
            case VirtualKey.H when control: e.Handled = true; find.Open(true); break;
            case VirtualKey.F3: e.Handled = true; find.Step(!shift); break;
            case VirtualKey.Escape when find.IsOpen: e.Handled = true; find.Close(); break;
            case VirtualKey.Escape: if (Core.Call("state").Part("sql")?.Flag("running") == true) { e.Handled = true; Core.Call("cancel"); } break;
            case VirtualKey.Pause when control: case VirtualKey.Cancel: e.Handled = true; Core.Call("cancel"); break;
            case VirtualKey.Down when alt: case VirtualKey.Up when alt:
                e.Handled = true;
                var place = Core.Call("statementStart", ("start", Box.SelectionStart), ("forward", e.Key == VirtualKey.Down));
                if (place.Part("at") != null) { Box.Select(place.Number("at"), 0); Reveal(place.Number("at")); }
                break;
            case VirtualKey.Z when control && shift: e.Handled = true; undoKey = true; Box.Redo(); break;
            case VirtualKey.Z when control: case VirtualKey.Y when control: undoKey = true; break;
            case (VirtualKey)187 when control: case VirtualKey.Add when control: e.Handled = true; SetFontSize(fontSize + 1); break;
            case (VirtualKey)189 when control: case VirtualKey.Subtract when control: e.Handled = true; SetFontSize(fontSize - 1); break;
            case VirtualKey.Number0 when control: case VirtualKey.NumberPad0 when control: e.Handled = true; SetFontSize(0); break;
        }
    }

    public void SetFontSize(int size)
    {
        var state = Core.Call("state").Part("editor")!.Value;
        Core.Call("editorSet", ("fontSize", size <= 0 ? state.Number("defaultFontSize") : Math.Max(9, Math.Min(32, size))));
        Settings(Core.Call("state").Part("editor")!.Value);
    }

    /// <summary>Run: the statement the cursor is in, or every statement the selection touches. Run All: all of the tab.</summary>
    public void Run(bool all)
    {
        if (AutoFormat == "onRun") Format(all, quiet: true);
        Core.Call("runScope", ("scope", all ? "all" : "statement"), ("start", Box.SelectionStart), ("length", Box.SelectionLength));
    }

    public void Format(bool all, bool quiet = false)
    {
        var answer = Core.Call("format", ("all", all), ("start", Box.SelectionStart), ("length", Box.SelectionLength));
        if (answer.Part("edit") is JsonElement edit) { Apply(edit, "command", ""); Reveal(Box.SelectionStart); }
    }

    public void FocusBox() => Box.Focus(FocusState.Programmatic);
    public void OpenFind(bool replace) => find.Open(replace);

    // MARK: where things are

    private Rect Place(int index, bool trailing = false)
    {
        Rect rect;
        if (text.Length == 0) return new Rect(shift.X, shift.Y + (double.IsNaN(top0) ? 0 : top0), 0, lineHeight > 0 ? lineHeight : fontSize * 1.34);
        try { rect = Box.GetRectFromCharacterIndex(Math.Max(0, Math.Min(index, text.Length)), trailing); }
        catch (Exception) { rect = Box.GetRectFromCharacterIndex(text.Length - 1, true); }
        rect.X += shift.X; rect.Y += shift.Y;
        return rect;
    }

    private int LineOf(int index)
    {
        var at = Array.BinarySearch(starts, index);
        return at >= 0 ? at : ~at - 1;
    }

    private int LineEnd(int line) => line + 1 < starts.Length ? starts[line + 1] - 1 : text.Length;

    /// <summary>Brings a place of the text into view.</summary>
    public void Reveal(int index)
    {
        if (scroller == null) return;
        Box.UpdateLayout();
        var rect = Place(index);
        double? x = null, y = null;
        if (rect.Y < Pad) y = scroller.VerticalOffset + rect.Y - Pad - rect.Height;
        else if (rect.Y + rect.Height > scroller.ViewportHeight - Pad) y = scroller.VerticalOffset + rect.Y + 2 * rect.Height - scroller.ViewportHeight + Pad;
        if (rect.X < Pad) x = scroller.HorizontalOffset + rect.X - 4 * Pad;
        else if (rect.X > scroller.ViewportWidth - 2 * Pad) x = scroller.HorizontalOffset + rect.X - scroller.ViewportWidth + 6 * Pad;
        if (x != null || y != null) scroller.ChangeView(x == null ? null : Math.Max(0, x.Value), y == null ? null : Math.Max(0, y.Value), null, true);
    }

    private void Queue()
    {
        if (queued) return;
        queued = true;
        DispatcherQueue.TryEnqueue(() => { queued = false; Paint(); });
    }

    // MARK: painting

    private void Paint()
    {
        if (painting || scroller == null || XamlRoot == null || area.ActualHeight < 4) return;
        painting = true;
        try { PaintNow(); }
        catch (Exception problem) { App.Say("editor: " + problem); }
        finally { painting = false; }
    }

    private void PaintNow()
    {
        var clock = Stopwatch.GetTimestamp();
        if (Box.Text != text) Took(Box.Text);
        // Where the box's coordinates are from: its own corner, or the corner of all of its text.
        // (A letter that is far out of sight has no place: the height of a line is taken while the first one is in sight.)
        if (text.Length > 0 && scroller!.VerticalOffset < 0.5)
        {
            var first = Box.GetRectFromCharacterIndex(0, false);
            if (first.Height > 4) { lineHeight = first.Height; top0 = first.Y; }
            // (From one line to the next is a little more than a letter is high, and not a whole number.)
            if (first.Height > 4 && starts.Length > 1)
            {
                var step = Box.GetRectFromCharacterIndex(Math.Min(text.Length - 1, starts[1]), false).Y - first.Y;
                if (step >= first.Height && step < 2 * first.Height) lineHeight = step;
            }
        }
        if (lineHeight <= 4 && text.Length > 0)
        {
            var near = Box.GetRectFromCharacterIndex(Math.Min(text.Length - 1, Box.SelectionStart), false);
            if (near.Height > 4) lineHeight = near.Height;
        }
        var height = starts.Length > 100 && scroller.ExtentHeight > scroller.ViewportHeight ? scroller.ExtentHeight / starts.Length : lineHeight > 4 ? lineHeight : fontSize * 1.34;
        if (ownAdvance == 0)
        {
            var probe = new TextBlock { Text = new string('0', 100), FontFamily = Mono, FontSize = fontSize };
            probe.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            ownAdvance = probe.DesiredSize.Width / 100;
            gutter.Width = GutterMarks + Math.Max(3, starts.Length.ToString().Length) * ownAdvance + 12;
        }
        var digits = Math.Max(3, starts.Length.ToString().Length);
        var wanted = GutterMarks + digits * ownAdvance + 12;
        if (Math.Abs(gutter.Width - wanted) > 0.5) gutter.Width = wanted;

        var topLine = Math.Min(starts.Length - 1, Math.Max(0, (int)(scroller!.VerticalOffset / height) - 1));
        // Where the box's places are counted from: the corner of its text (which goes along when the text is scrolled),
        // or the corner of what is seen of it. Far down in a long text the two are far apart, and the place of a line in sight says which.
        if (scroller.VerticalOffset > scroller.ViewportHeight + 4 * height && topLine + 2 < starts.Length)
            contentRelative = Box.GetRectFromCharacterIndex(starts[topLine + 2], false).Y > scroller.VerticalOffset / 2;
        var corner = contentRelative ? textView ?? presenter : presenter ?? textView;
        shift = corner != null ? corner.TransformToVisual(area).TransformPoint(new Point(0, 0)) : new Point(0, 0);
        var count = (int)(area.ActualHeight / height) + 3;
        var lastLine = Math.Min(starts.Length - 1, topLine + count);
        int from = starts[topLine], to = LineEnd(lastLine);
        int selStart = Box.SelectionStart, selLength = Box.SelectionLength;
        var view = Core.Call("editorView", ("from", from), ("count", to - from), ("start", selStart), ("length", selLength));
        var runs = view.Part("runs")!.Value.EnumerateArray().Select(v => v.GetInt32()).ToArray();

        var caretLine = LineOf(Math.Min(selStart, text.Length));
        var focused = Box.FocusState != FocusState.Unfocused;
        var seen = new HashSet<int>();
        var tops = new Dictionary<int, double>();
        var run = 0;
        var counts = new int[6];
        for (var line = topLine; line <= lastLine; line++)
        {
            int start = starts[line], end = LineEnd(line);
            var origin = Place(start);
            tops[line] = origin.Y;
            if (origin.Y + height < 0 || origin.Y > area.ActualHeight) { while (run < runs.Length && runs[run] + runs[run + 1] <= end) run += 3; continue; }
            seen.Add(line);
            Number(line, origin.Y, height, line == caretLine);
            if (highContrast) continue;
            // The pieces of the line: each run of one colour.
            var pieces = new List<(int Start, int Length, int Role)>();
            var at = start;
            while (run < runs.Length && runs[run] + runs[run + 1] <= start) run += 3;
            var look = run;
            while (look < runs.Length && runs[look] < end)
            {
                int a = Math.Max(runs[look], start), b = Math.Min(runs[look] + runs[look + 1], end);
                if (a > at) pieces.Add((at, a - at, 0));
                if (b > a) { pieces.Add((a, b - a, runs[look + 2])); counts[Math.Min(5, runs[look + 2])]++; }
                at = Math.Max(at, b);
                if (runs[look] + runs[look + 1] > end) break;
                look += 3;
            }
            if (at < end) pieces.Add((at, end - at, 0));
            if (selLength > 0 && focused && selStart < end && selStart + selLength > start)
            {
                // What is selected stands on the system's highlight: in the colour of text on it.
                var split = new List<(int Start, int Length, int Role)>();
                foreach (var piece in pieces)
                {
                    int a = piece.Start, b = piece.Start + piece.Length, from2 = Math.Max(a, selStart), to2 = Math.Min(b, selStart + selLength);
                    if (from2 >= to2) { split.Add(piece); continue; }
                    if (from2 > a) split.Add((a, from2 - a, piece.Role));
                    split.Add((from2, to2 - from2, 6));
                    if (to2 < b) split.Add((to2, b - to2, piece.Role));
                }
                pieces = split;
            }
            Line(line, start, end, origin, pieces);
        }
        foreach (var gone in lines.Keys.Where(k => !seen.Contains(k)).ToList()) { over.Children.Remove(lines[gone].Panel); lines.Remove(gone); }
        foreach (var gone in numbers.Keys.Where(k => !seen.Contains(k)).ToList()) { gutter.Children.Remove(numbers[gone]); numbers.Remove(gone); }

        // The line of the cursor, the cursor itself, and the bracket's partner.
        if (selLength == 0 && tops.TryGetValue(caretLine, out var caretTop))
        {
            lineBand.Visibility = Visibility.Visible;
            lineBand.Width = area.ActualWidth; lineBand.Height = height;
            Canvas.SetTop(lineBand, caretTop);
        }
        else lineBand.Visibility = Visibility.Collapsed;
        var pair = view.Part("brackets")?.EnumerateArray().Select(v => v.GetInt32()).ToArray();
        Bracket(bracketA, pair?[0], from, to);
        Bracket(bracketB, pair?[1], from, to);

        // The statement of the cursor, and which statements were run.
        var statement = view.Part("statement")?.EnumerateArray().Select(v => v.GetInt32()).ToArray();
        if (statement != null && tops.Count > 0)
        {
            int a = Math.Max(topLine, LineOf(statement[0])), b = Math.Min(lastLine, LineOf(statement[0] + statement[1]));
            if (a <= b && tops.ContainsKey(a) && tops.ContainsKey(b))
            {
                statementBar.Visibility = Visibility.Visible;
                statementBar.Height = tops[b] + height - tops[a];
                Canvas.SetLeft(statementBar, gutter.Width - 4); Canvas.SetTop(statementBar, tops[a]);
            }
            else statementBar.Visibility = Visibility.Collapsed;
        }
        else statementBar.Visibility = Visibility.Collapsed;
        foreach (var mark in marks) gutter.Children.Remove(mark);
        marks.Clear();
        var said = new StringBuilder();
        var list = view.Part("marks")!.Value.EnumerateArray().Select(v => v.GetInt32()).ToArray();
        for (var i = 0; i + 1 < list.Length; i += 2)
        {
            var line = LineOf(list[i]);
            said.Append(line + 1).Append(list[i + 1] == 1 ? ":run " : ":not run ");
            if (tops.TryGetValue(line, out var y) && seen.Contains(line)) Mark(y, height, list[i + 1] == 1);
        }
        markSummary.Text = said.ToString().Trim();

        // The error: a wavy line under its place, and what DuckDB says beside the line.
        if (view.Part("error") is JsonElement error && tops.TryGetValue(LineOf(error.Number("start")), out var errorTop))
        {
            int start = error.Number("start"), length = error.Number("length");
            var line = LineOf(start);
            if (length == 0 && start > starts[line]) { start -= 1; length = 1; }
            double left = Place(start).X, right = length > 0 ? Place(start + length - 1, true).X : left + ownAdvance;
            var points = new PointCollection();
            var up = true;
            for (var x = left; x <= right + 0.1; x += 2) { points.Add(new Point(x, errorTop + height - 1.5 + (up ? -1.5 : 1.5))); up = !up; }
            squiggle.Points = points;
            squiggle.Visibility = Visibility.Visible;
            errorText.Text = error.Text("beside");
            ToolTipService.SetToolTip(errorNote, error.Text("message"));
            var lineRight = LineEnd(line) > starts[line] ? Place(LineEnd(line) - 1, true).X : Place(starts[line]).X;
            var room = area.ActualWidth - lineRight - 18 - 16;
            errorNote.Visibility = Visibility.Visible;
            if (room >= 90) { errorNote.MaxWidth = room; Canvas.SetLeft(errorNote, lineRight + 18); Canvas.SetTop(errorNote, errorTop); }
            else
            {
                errorNote.MaxWidth = Math.Max(90, area.ActualWidth - 32);
                errorNote.Measure(new Size(errorNote.MaxWidth, double.PositiveInfinity));
                Canvas.SetLeft(errorNote, Math.Max(8, area.ActualWidth - 16 - errorNote.DesiredSize.Width)); Canvas.SetTop(errorNote, errorTop + height);
            }
        }
        else { squiggle.Visibility = Visibility.Collapsed; errorNote.Visibility = Visibility.Collapsed; errorText.Text = ""; }

        var took = (Stopwatch.GetTimestamp() - clock) * 1000.0 / Stopwatch.Frequency;
        paintSummary.Text = $"lines {topLine + 1}-{lastLine + 1} keyword {counts[1]} string {counts[2]} number {counts[3]} comment {counts[4]} function {counts[5]} theme {(highContrast ? "contrast" : dark ? "dark" : "light")} size {fontSize} from {(contentRelative ? "text" : "view")} line {height:0.##} at {scroller.VerticalOffset:0} of {scroller.ExtentHeight:0}";
        if (timingFile != null && changedAt != 0)
        {
            var whole = (Stopwatch.GetTimestamp() - changedAt) * 1000.0 / Stopwatch.Frequency;
            changedAt = 0;
            try { File.AppendAllText(timingFile, FormattableString.Invariant($"{text.Length}\t{starts.Length}\t{took:F2}\t{whole:F2}\t{handlerTook:F2}\t{coreTook:F2}\n")); } catch (IOException) { }
        }
    }

    private void Bracket(Rectangle box, int? index, int from, int to)
    {
        if (index is not int at || at < from || at >= to || highContrast) { box.Visibility = Visibility.Collapsed; return; }
        Rect a = Place(at), b = Place(at, true);
        box.Visibility = Visibility.Visible;
        box.Width = Math.Max(2, b.X - a.X); box.Height = a.Height;
        Canvas.SetLeft(box, a.X); Canvas.SetTop(box, a.Y);
    }

    private void Number(int line, double top, double height, bool current)
    {
        if (!numbers.TryGetValue(line, out var block))
        {
            block = new TextBlock { Text = (line + 1).ToString(), FontFamily = Mono, TextAlignment = TextAlignment.Right, IsHitTestVisible = false };
            numbers[line] = block;
            gutter.Children.Add(block);
        }
        block.FontSize = Math.Max(9, fontSize - 2);
        block.Width = gutter.Width - GutterMarks - 10;
        block.Foreground = current ? foreground : dimBrush;
        Canvas.SetLeft(block, GutterMarks);
        Canvas.SetTop(block, top + (height - block.FontSize * 1.33) / 2);
    }

    private void Mark(double top, double height, bool done)
    {
        FrameworkElement mark = done
            ? new FontIcon { Glyph = "\uE73E", FontSize = 10, Foreground = dimBrush }
            : new Ellipse { Width = 7, Height = 7, StrokeThickness = 1.1, Stroke = dimBrush, Fill = new SolidColorBrush(Colors.Transparent) };
        ToolTipService.SetToolTip(mark, done ? "This statement was run in this tab." : "This statement has not been run in this tab. Ctrl+Enter runs it.");
        Canvas.SetLeft(mark, done ? 4 : 6);
        Canvas.SetTop(mark, top + (height - (done ? 12 : 7)) / 2);
        marks.Add(mark);
        gutter.Children.Add(mark);
    }

    private Brush Ink(int role) => role == 6 ? selectedBrush : role > 0 && role < roleBrushes.Length ? roleBrushes[role] : foreground;

    /// <summary>The letters of a line, in their colours, where the box has them.</summary>
    private void Line(int line, int start, int end, Rect origin, List<(int Start, int Length, int Role)> pieces)
    {
        var content = text.Substring(start, end - start);
        var simple = true;
        foreach (var c in content) if (c > 0x7E || c < 0x20) { simple = false; break; }
        // How wide the box makes a letter of this line; where that is the width letters have here, the line is one piece of text.
        double advance = ownAdvance;
        var whole = false;
        if (simple && content.Length > 0)
        {
            advance = (Place(end - 1, true).X - origin.X) / content.Length;
            whole = Math.Abs(advance - ownAdvance) * content.Length < 0.75;
        }
        var key = new StringBuilder(content.Length + pieces.Count * 4 + 16);
        key.Append(whole ? 'w' : 'p').Append(Math.Round(advance, 3)).Append('|').Append(content);
        foreach (var piece in pieces) key.Append('|').Append(piece.Start - start).Append(':').Append(piece.Role);
        if (!lines.TryGetValue(line, out var visual))
        {
            visual = new LineVisual();
            visual.Panel.IsHitTestVisible = false;
            lines[line] = visual;
            over.Children.Add(visual.Panel);
        }
        Canvas.SetLeft(visual.Panel, origin.X);
        Canvas.SetTop(visual.Panel, origin.Y);
        var wanted = key.ToString();
        if (visual.Key == wanted) return;
        visual.Key = wanted;
        visual.Panel.Children.Clear();
        if (content.Length == 0) return;
        if (whole)
        {
            var block = new TextBlock { FontFamily = Mono, FontSize = fontSize, Foreground = foreground, IsTextScaleFactorEnabled = Box.IsTextScaleFactorEnabled };
            foreach (var piece in pieces)
            {
                var part = new Run { Text = text.Substring(piece.Start, piece.Length) };
                if (piece.Role > 0) part.Foreground = Ink(piece.Role);
                block.Inlines.Add(part);
            }
            visual.Panel.Children.Add(block);
            return;
        }
        // Otherwise in short pieces, each put where the box has its first letter.
        foreach (var piece in pieces)
        {
            for (var at = piece.Start; at < piece.Start + piece.Length;)
            {
                var stop = Math.Min(piece.Start + piece.Length, at + 12);
                if (!simple)
                {
                    // (A tab is a gap; a pair of surrogates stays together.)
                    var tabAt = text.IndexOf('\t', at, stop - at);
                    if (tabAt == at) { at += 1; continue; }
                    if (tabAt > at) stop = tabAt;
                    if (stop < piece.Start + piece.Length && char.IsHighSurrogate(text[stop - 1])) stop += 1;
                }
                var block = new TextBlock { Text = text.Substring(at, stop - at), FontFamily = Mono, FontSize = fontSize,
                                            Foreground = Ink(piece.Role) };
                Canvas.SetLeft(block, simple ? (at - start) * advance : Place(at).X - origin.X);
                visual.Panel.Children.Add(block);
                at = stop;
            }
        }
    }

    // MARK: find and replace

    /// <summary>The bar at the editor's upper right corner: Find, and with Ctrl+H Replace.</summary>
    private sealed class FindBar : UserControl
    {
        private readonly SqlEditor editor;
        private readonly TextBox what = new() { PlaceholderText = "Find", Width = 200 };
        private readonly TextBox with = new() { PlaceholderText = "Replace with", Width = 200 };
        private readonly TextBlock count = new() { VerticalAlignment = VerticalAlignment.Center, MinWidth = 64, Margin = new Thickness(4, 0, 0, 0) };
        private readonly StackPanel replaceRow = new() { Orientation = Orientation.Horizontal, Spacing = 4 };
        public bool IsOpen => Visibility == Visibility.Visible;

        public FindBar(SqlEditor editor)
        {
            this.editor = editor;
            Visibility = Visibility.Collapsed;
            HorizontalAlignment = HorizontalAlignment.Right; VerticalAlignment = VerticalAlignment.Top;
            Margin = new Thickness(0, 6, 22, 0);
            var frame = new Border { Padding = new Thickness(8), CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1) };
            Content = frame;
            // (Brushes that follow the theme: a style, not a brush looked up once.)
            frame.Style = (Style)Microsoft.UI.Xaml.Markup.XamlReader.Load("<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='Border'>" +
                "<Setter Property='Background' Value='{ThemeResource SolidBackgroundFillColorQuarternaryBrush}'/><Setter Property='BorderBrush' Value='{ThemeResource SurfaceStrokeColorFlyoutBrush}'/></Style>");
            AutomationProperties.SetAutomationId(what, "Sql.Find");
            AutomationProperties.SetName(what, "Find");
            AutomationProperties.SetAutomationId(with, "Sql.Replace");
            AutomationProperties.SetName(with, "Replace with");
            AutomationProperties.SetAutomationId(count, "Sql.FindCount");
            count.Style = (Style)Microsoft.UI.Xaml.Markup.XamlReader.Load("<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='TextBlock'>" +
                "<Setter Property='Foreground' Value='{ThemeResource TextFillColorSecondaryBrush}'/></Style>");
            var findRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4 };
            findRow.Children.Add(what);
            findRow.Children.Add(Button("\uE70E", "Previous (Shift+F3)", "Sql.FindPrevious", () => Step(false)));
            findRow.Children.Add(Button("\uE70D", "Next (F3)", "Sql.FindNext", () => Step(true)));
            findRow.Children.Add(count);
            findRow.Children.Add(Button("\uE711", "Close (Esc)", "Sql.FindClose", Close));
            replaceRow.Children.Add(with);
            var one = new Button { Content = "Replace" };
            one.Click += (_, _) => Replace(false);
            AutomationProperties.SetAutomationId(one, "Sql.ReplaceOne");
            var all = new Button { Content = "Replace All" };
            all.Click += (_, _) => Replace(true);
            AutomationProperties.SetAutomationId(all, "Sql.ReplaceAll");
            replaceRow.Children.Add(one);
            replaceRow.Children.Add(all);
            var rows = new StackPanel { Spacing = 6 };
            rows.Children.Add(findRow);
            rows.Children.Add(replaceRow);
            frame.Child = rows;
            what.TextChanged += (_, _) => Count();
            KeyEventHandler keys = (_, e) =>
            {
                if (e.Key == VirtualKey.Escape) { e.Handled = true; Close(); }
                else if (e.Key == VirtualKey.Enter || e.Key == VirtualKey.F3) { e.Handled = true; Step(!Down(VirtualKey.Shift)); }
            };
            what.KeyDown += keys;
            with.KeyDown += keys;
        }

        private static Button Button(string glyph, string tip, string id, Action action)
        {
            var button = new Button { Content = new FontIcon { Glyph = glyph, FontSize = 12 }, Padding = new Thickness(8, 6, 8, 6) };
            ToolTipService.SetToolTip(button, tip);
            AutomationProperties.SetName(button, tip);
            AutomationProperties.SetAutomationId(button, id);
            button.Click += (_, _) => action();
            return button;
        }

        public void Open(bool replace)
        {
            Visibility = Visibility.Visible;
            replaceRow.Visibility = replace ? Visibility.Visible : Visibility.Collapsed;
            var selected = editor.Box.SelectedText;
            if (selected.Length > 0 && selected.IndexOf('\r') < 0) what.Text = selected;
            what.Focus(FocusState.Programmatic);
            what.SelectAll();
            Count();
        }

        public void Close()
        {
            Visibility = Visibility.Collapsed;
            editor.FocusBox();
        }

        private List<int> Places()
        {
            var places = new List<int>();
            if (what.Text.Length == 0) return places;
            for (var at = editor.text.IndexOf(what.Text, StringComparison.OrdinalIgnoreCase); at >= 0; at = editor.text.IndexOf(what.Text, at + what.Text.Length, StringComparison.OrdinalIgnoreCase)) places.Add(at);
            return places;
        }

        private void Count(int current = -1)
        {
            var places = Places();
            count.Text = what.Text.Length == 0 ? "" : places.Count == 0 ? "None" : current >= 0 ? $"{current + 1} of {places.Count}" : $"{places.Count} found";
        }

        /// <summary>The next place, or the one before, from where the selection is; around the ends.</summary>
        public void Step(bool forward)
        {
            if (!IsOpen) { Open(false); return; }
            var places = Places();
            if (places.Count == 0) { Count(); return; }
            int from = editor.Box.SelectionStart, index;
            if (forward) { index = places.FindIndex(p => p > from || (p == from && editor.Box.SelectionLength != what.Text.Length)); if (index < 0) index = 0; }
            else { index = places.FindLastIndex(p => p < from); if (index < 0) index = places.Count - 1; }
            editor.Box.Select(places[index], what.Text.Length);
            editor.Reveal(places[index]);
            Count(index);
        }

        private void Replace(bool all)
        {
            var places = Places();
            if (places.Count == 0) return;
            if (all)
            {
                // One step for Undo: the stretch from the first place to the last, written anew.
                int first = places[0], last = places[^1] + what.Text.Length;
                var between = new StringBuilder();
                var at = first;
                foreach (var place in places) { between.Append(editor.text, at, place - at).Append(with.Text.Replace("\n", "\r")); at = place + what.Text.Length; }
                editor.origin = "command";
                try { editor.Box.Select(first, last - first); editor.Box.SelectedText = between.ToString(); }
                finally { editor.origin = ""; }
                Count();
                return;
            }
            if (!(editor.Box.SelectionLength == what.Text.Length && places.Contains(editor.Box.SelectionStart))) { Step(true); return; }
            editor.origin = "command";
            try { editor.Box.SelectedText = with.Text; }
            finally { editor.origin = ""; }
            Step(true);
        }
    }
}
