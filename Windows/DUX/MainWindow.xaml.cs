// The window of a database: one window, three modes (Ask, SQL, Terminal), as on the Mac. What it shows is
// the state of the core (the same models the Mac app's window has); what is done in it goes there as commands.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.UI.Input;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Storage.Pickers;
using Windows.System;

namespace Dux;

public sealed partial class MainWindow : Window
{
    private readonly DispatcherTimer timer = new();
    private readonly ResultGrid sqlGrid = new("sql", "Sql.Grid");
    private readonly ResultGrid askGrid = new("ask", "Ask.Grid");
    private readonly TerminalPane terminal = new();
    private readonly SqlEditor editor = new();
    private readonly Splitter splitter = new();
    private double editorHeight = 240;
    private readonly IntPtr handle;
    private bool rendering, closed, reallyClosing;
    private string mode = "", tabsShown = "", turnsShown = "";
    private string sqlKey = "", askKey = "", sqlChartFor = "", askChartFor = "", textId = "";
    private readonly List<KeyboardAccelerator> editorKeys = new();

    public MainWindow(string[] arguments)
    {
        InitializeComponent();
        handle = WinRT.Interop.WindowNative.GetWindowHandle(this);
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(TitleBarArea);
        Title = "DUX";
        SqlGridHost.Content = sqlGrid;
        EditorHost.Content = editor;
        SplitterHost.Content = splitter;
        splitter.Moved += by => { editorHeight = Math.Max(60, EditorRow.ActualHeight + by); FitEditor(); };
        splitter.Settled += () => Core.Call("editorSet", ("editorHeight", (int)EditorRow.ActualHeight));
        SqlView.SizeChanged += (_, _) => FitEditor();
        AskGridHost.Content = askGrid;
        TerminalHost.Content = terminal;
        Placement.Restore(this, handle);
        var icon = Path.Combine(AppContext.BaseDirectory, "Assets", "DUX.ico");
        if (File.Exists(icon)) AppWindow.SetIcon(icon);
        var picture = Path.Combine(AppContext.BaseDirectory, "Assets", "DUX.png");
        if (File.Exists(picture)) TitleIcon.Source = new BitmapImage(new Uri(picture)); else TitleIcon.Visibility = Visibility.Collapsed;
        AddKeys();
        Root.Loaded += (_, _) => { PassModesThrough(); CaptionButtons(); Render(); };
        Root.SizeChanged += (_, _) => PassModesThrough();
        Root.ActualThemeChanged += (_, _) => { sqlChartFor = ""; askChartFor = ""; terminal.Changed(); CaptionButtons(); Render(); };
        CaptionButtons();
        AppWindow.Closing += OnClosing;

        Core.Event += OnEvent;
        var problem = Core.Start(arguments);
        if (problem != null)
        {
            SqlView.Visibility = Visibility.Visible;
            SqlError.Title = "DUX cannot start";
            SqlError.Message = problem;
            SqlError.IsOpen = true;
            closed = true;
            return;
        }
        timer.Interval = TimeSpan.FromMilliseconds(15);
        timer.Tick += (_, _) => { Core.Pump(); terminal.Paint(); };
        timer.Start();
    }

    // MARK: what the core says

    private void OnEvent(JsonElement e)
    {
        switch (e.Text("event"))
        {
            case "state": Render(); break;
            case "editor": editor.Assist(); break;
            case "rows": (e.Text("target") == "ask" ? askGrid : sqlGrid).Rows(e); break;
            case "chart": ShowChart(e); break;
            case "terminal": terminal.Changed(); break;
            case "closed": reallyClosing = true; Close(); break;
        }
    }

    private void Render()
    {
        if (closed || Root.XamlRoot == null) return;
        // (The text comes with the state only when it is not the one the editor has: another tab, a file opened into this one.)
        var state = Core.Call("state", ("textHave", textId));
        rendering = true;
        try
        {
            Title = state.Text("windowTitle");
            TitleText.Text = state.Text("title");
            SubtitleText.Text = state.Text("subtitle");
            ToolTipService.SetToolTip(SubtitleText, state.Text("subtitle"));
            ShowMode(state.Text("mode"));
            RenderTabs(state);
            RenderSql(state.Part("sql")!.Value);
            RenderAsk(state.Part("ask")!.Value);
            var banner = state.Part("terminal")!.Value.Text("banner");
            TerminalBanner.Message = banner;
            TerminalBanner.IsOpen = banner.Length > 0;
        }
        finally { rendering = false; }
    }

    private void ShowMode(string now)
    {
        var item = now == "ask" ? ModeAsk : now == "terminal" ? ModeTerminal : ModeSql;
        if (Modes.SelectedItem != item) Modes.SelectedItem = item;
        if (now == mode) return;
        mode = now;
        AskView.Visibility = now == "ask" ? Visibility.Visible : Visibility.Collapsed;
        SqlView.Visibility = now == "sql" ? Visibility.Visible : Visibility.Collapsed;
        TerminalView.Visibility = now == "terminal" ? Visibility.Visible : Visibility.Collapsed;
        // (In the terminal every key but the modes' is the client's.)
        foreach (var key in editorKeys) key.IsEnabled = now != "terminal";
        if (now == "ask") AskInput.Focus(FocusState.Programmatic);
        else if (now == "sql") editor.FocusBox();
        else { terminal.Changed(); terminal.Focus(FocusState.Programmatic); }
    }

    private void RenderTabs(JsonElement state)
    {
        var tabs = state.Part("tabs")!.Value.EnumerateArray().ToList();
        var signature = string.Join("\u001f", tabs.Select(t => t.Text("id") + "\u001e" + t.Text("title")));
        if (signature != tabsShown)
        {
            tabsShown = signature;
            Tabs.TabItems.Clear();
            foreach (var tab in tabs)
            {
                var item = new TabViewItem { Header = tab.Text("title"), IsClosable = tabs.Count > 1, IconSource = new SymbolIconSource { Symbol = Symbol.Document } };
                AutomationProperties.SetName(item, tab.Text("title"));
                Tabs.TabItems.Add(item);
            }
        }
        var selected = state.Number("selected");
        if (Tabs.SelectedIndex != selected && selected < Tabs.TabItems.Count) Tabs.SelectedIndex = selected;
        // The editor's text is the person's; it is replaced when another tab is shown, or when the text was changed behind it (a file opened into the tab).
        if (state.Part("text") != null) editor.Show(state.Text("tabId"), state.Text("text"));
        textId = state.Text("textId");
        var settings = state.Part("editor")!.Value;
        editor.Settings(settings);
        if (settings.Number("editorHeight") > 0 && Math.Abs(settings.Number("editorHeight") - editorHeight) >= 1) { editorHeight = settings.Number("editorHeight"); FitEditor(); }
    }

    private void RenderSql(JsonElement sql)
    {
        var running = sql.Flag("running");
        RunText.Text = running ? "Cancel" : "Run";
        RunAllButton.IsEnabled = !running;
        RunIcon.Glyph = running ? "\uE71A" : "\uE768";
        AutomationProperties.SetName(RunButton, running ? "Cancel" : "Run");
        SqlStatus.Text = sql.Text("status");
        // Statements above the one that is previewed have not been run: a button runs them.
        var pending = running ? "" : sql.Text("pendingRun");
        RunPendingButton.Content = pending;
        RunPendingButton.Visibility = pending.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        var live = Core.Call("state").Part("editor")!.Value.Flag("livePreview");
        if (LiveToggle.IsChecked != live) LiveToggle.IsChecked = live;
        ToolTipService.SetToolTip(LiveToggle, live ? "Live Preview is on: queries are previewed as you type" : "Live Preview is off: queries run with Ctrl+Enter only");
        // (While a newer text is previewed, or it is wrong, the last result stays, dimmed.)
        sqlGrid.Opacity = sql.Flag("dimmed") ? 0.55 : 1;
        var body = sql.Text("body");
        var result = body == "grid" ? sql.Part("result") : null;
        sqlGrid.Show(result);
        SqlChartToggle.IsEnabled = result != null;
        var chart = result != null && SqlChartToggle.IsChecked == true;
        sqlGrid.Visibility = result != null && !chart ? Visibility.Visible : Visibility.Collapsed;
        SqlChart.Visibility = chart ? Visibility.Visible : Visibility.Collapsed;
        SqlError.IsOpen = body == "error";
        if (body == "error") { SqlError.Title = sql.Text("errorTitle"); SqlError.Message = sql.Text("message"); }
        SqlMessage.Text = body is "empty" or "message" or "running" ? sql.Text("message") : chart ? sqlChartNote : "";
        sqlKey = result?.Text("key") ?? "";
        if (chart) RequestChart("sql", sqlKey, SqlResultArea, ref sqlChartFor); else sqlChartFor = "";
    }

    private string sqlChartNote = "";

    private void RenderAsk(JsonElement ask)
    {
        var unavailable = ask.Text("unavailable");
        var running = ask.Flag("running");
        AskInput.IsEnabled = unavailable.Length == 0;
        AskButton.IsEnabled = unavailable.Length == 0;
        AskButtonText.Text = running ? "Stop" : "Ask";
        AskIcon.Glyph = running ? "\uE71A" : "\uE724";
        AutomationProperties.SetName(AskButton, running ? "Stop" : "Ask");
        AskRing.IsActive = running;
        AskProgress.Text = ask.Text("progress");

        var turns = ask.Part("turns")!.Value;
        var models = ask.Part("models");
        var raw = unavailable + "\u001f" + turns.GetRawText() + "\u001f" + (models?.GetRawText() ?? "");
        if (raw != turnsShown)
        {
            turnsShown = raw;
            Turns.Children.Clear();
            if (unavailable.Length > 0)
                Turns.Children.Add(new InfoBar { Severity = InfoBarSeverity.Informational, IsOpen = true, IsClosable = false, Title = "Asking is not ready", Message = unavailable });
            if (models != null)
            {
                foreach (var row in models.Value.EnumerateArray()) Turns.Children.Add(ModelCard(row));
                Turns.Children.Add(new TextBlock { Text = ask.Text("memory"), Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"], Foreground = Brush("TextFillColorSecondaryBrush") });
            }
            else if (turns.GetArrayLength() == 0)
                Turns.Children.Add(Welcome());
            foreach (var turn in turns.EnumerateArray()) Turns.Children.Add(Turn(turn));
            AskScroll.UpdateLayout();
            AskScroll.ChangeView(null, AskScroll.ScrollableHeight, null, true);
        }

        var result = ask.Part("result");
        AskResult.Visibility = result != null ? Visibility.Visible : Visibility.Collapsed;
        askGrid.Show(result);
        if (result is JsonElement shown)
        {
            AskResultTitle.Text = shown.Text("title");
            var key = shown.Text("key");
            if (key != askKey) { askKey = key; AskChartToggle.IsChecked = shown.Flag("chart"); askChartFor = ""; }
            var chart = AskChartToggle.IsChecked == true;
            askGrid.Visibility = chart ? Visibility.Collapsed : Visibility.Visible;
            AskChart.Visibility = chart ? Visibility.Visible : Visibility.Collapsed;
            AskChartNote.Visibility = chart ? Visibility.Visible : Visibility.Collapsed;
            if (chart) RequestChart("ask", key + "|" + shown.Flag("chart"), AskResultArea, ref askChartFor); else askChartFor = "";
        }
        else askKey = "";
    }

    private static Brush Brush(string name) => (Brush)Application.Current.Resources[name];

    /// One model that can be downloaded: what it is, how large, where it comes from, and how far its download is.
    private static UIElement ModelCard(JsonElement row)
    {
        var id = row.Text("id");
        var state = row.Text("state");
        var caption = (Style)Application.Current.Resources["CaptionTextBlockStyle"];
        var text = new StackPanel { Spacing = 4 };
        var title = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        title.Children.Add(new TextBlock { Text = row.Text("name"), Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"] });
        if (row.Flag("recommended")) title.Children.Add(new TextBlock { Text = "Recommended", Style = caption, Foreground = Brush("AccentTextFillColorPrimaryBrush"), VerticalAlignment = VerticalAlignment.Center });
        text.Children.Add(title);
        foreach (var line in new[] { row.Text("summary"), row.Text("facts"), row.Text("origin") })
            if (line.Length > 0) text.Children.Add(new TextBlock { Text = line, Style = caption, TextWrapping = TextWrapping.Wrap, Foreground = Brush("TextFillColorSecondaryBrush") });
        if (state is "downloading" or "paused" or "verifying")
            text.Children.Add(new ProgressBar { Minimum = 0, Maximum = 1, Value = row.Part("fraction")?.GetDouble() ?? 0, IsIndeterminate = state == "verifying", ShowPaused = state == "paused", Margin = new Thickness(0, 6, 0, 2) });
        var status = row.Text("status");
        if (status.Length > 0)
        {
            var line = new TextBlock { Text = status, Style = caption, TextWrapping = TextWrapping.Wrap };
            AutomationProperties.SetAutomationId(line, "Model.Status." + id);
            text.Children.Add(line);
        }
        var card = new Grid { Padding = new Thickness(16, 12, 16, 12), ColumnSpacing = 16, CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1),
                              Background = Brush("CardBackgroundFillColorDefaultBrush"), BorderBrush = Brush("CardStrokeColorDefaultBrush") };
        card.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        card.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        card.Children.Add(text);
        string? label = state switch { "none" or "failed" => row.Flag("fits") ? "Download" : null, "paused" => "Resume", "downloading" => "Pause", _ => null };
        if (label != null)
        {
            var button = new Button { Content = label, VerticalAlignment = VerticalAlignment.Center };
            if (label == "Download" && row.Flag("recommended")) button.Style = (Style)Application.Current.Resources["AccentButtonStyle"];
            AutomationProperties.SetAutomationId(button, "Model." + label + "." + id);
            AutomationProperties.SetName(button, label + " " + row.Text("name"));
            button.Click += (_, _) => Core.Call(label == "Pause" ? "modelPause" : "modelDownload", ("id", id));
            Grid.SetColumn(button, 1);
            card.Children.Add(button);
        }
        return card;
    }

    private static UIElement Welcome()
    {
        var panel = new StackPanel { Spacing = 8, Margin = new Thickness(0, 40, 0, 0), HorizontalAlignment = HorizontalAlignment.Center };
        panel.Children.Add(new TextBlock { Text = "Ask about your data", Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"], HorizontalAlignment = HorizontalAlignment.Center });
        panel.Children.Add(new TextBlock
        {
            Text = "Ask a question about the data in this database, or about a file: drop a Parquet or CSV file on the window, or name it in the question.\nThe answer comes from a model that runs on this computer. Nothing is sent anywhere.",
            TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center, MaxWidth = 520,
            Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
        });
        return panel;
    }

    private static UIElement Turn(JsonElement turn)
    {
        var secondary = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"];
        var panel = new StackPanel { Spacing = 8, Margin = new Thickness(0, 0, 0, 14) };
        panel.Children.Add(new Border
        {
            Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
            BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"], BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8), Padding = new Thickness(14, 10, 14, 10), HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(80, 0, 0, 0),
            Child = new TextBlock { Text = turn.Text("question"), TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true },
        });
        foreach (var step in turn.Part("steps")!.Value.EnumerateArray())
        {
            var line = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
            var state = step.Text("state");
            if (state == "running") line.Children.Add(new ProgressRing { Width = 14, Height = 14, IsActive = true });
            else line.Children.Add(new FontIcon { Glyph = state == "failed" ? "\uE711" : "\uE73E", FontSize = 12, Foreground = secondary });
            var label = new TextBlock { Text = step.Text("title"), Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"], Foreground = secondary, VerticalAlignment = VerticalAlignment.Center };
            if (step.Text("sql").Length > 0) ToolTipService.SetToolTip(label, step.Text("sql"));
            line.Children.Add(label);
            panel.Children.Add(line);
        }
        foreach (var block in turn.Part("blocks")!.Value.EnumerateArray())
        {
            switch (block.Text("kind"))
            {
                case "prose":
                    var prose = block.Text("text");
                    panel.Children.Add(new TextBlock { Text = prose, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true, LineHeight = 22 });
                    break;
                case "data":
                    panel.Children.Add(new TextBlock { Text = "▦  " + block.Text("text"), Foreground = secondary, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"] });
                    break;
                case "proposal":
                    panel.Children.Add(new InfoBar { Severity = InfoBarSeverity.Warning, IsOpen = true, IsClosable = false, Title = "Proposed, not run", Message = block.Text("text") });
                    break;
            }
        }
        var footer = turn.Text("footer");
        if (footer.Length > 0)
        {
            if (turn.Text("state") == "failed") panel.Children.Add(new InfoBar { Severity = InfoBarSeverity.Error, IsOpen = true, IsClosable = false, Message = footer });
            else panel.Children.Add(new TextBlock { Text = footer, Foreground = secondary, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"] });
        }
        return panel;
    }

    // MARK: charts

    private void RequestChart(string target, string key, FrameworkElement area, ref string askedFor)
    {
        if (area.ActualWidth < 60 || area.ActualHeight < 60) return;
        var dark = Root.ActualTheme == ElementTheme.Dark;
        var wanted = $"{key}|{(int)area.ActualWidth}x{(int)area.ActualHeight}|{dark}";
        if (wanted == askedFor) return;
        askedFor = wanted;
        Core.Call("chart", ("target", target), ("width", (int)area.ActualWidth - 24), ("height", (int)area.ActualHeight - 16),
                  ("scale", Root.XamlRoot.RasterizationScale), ("dark", dark));
    }

    private void ShowChart(JsonElement e)
    {
        var ask = e.Text("target") == "ask";
        var image = ask ? AskChart : SqlChart;
        var file = e.Text("file");
        var note = e.Text("note");
        if (file.Length > 0)
        {
            var bitmap = new BitmapImage();
            using (var stream = File.OpenRead(file)) bitmap.SetSource(stream.AsRandomAccessStream());
            image.Source = bitmap;
            image.Stretch = Stretch.Fill;
            // The picture at its own size; smaller, in proportion, where the place for it is smaller than the chart can be.
            var area = ask ? AskResultArea : SqlResultArea;
            double width = e.Part("width")?.GetDouble() ?? 0, height = e.Part("height")?.GetDouble() ?? 0;
            if (width > 0 && height > 0)
            {
                var fit = Math.Min(1, Math.Min((area.ActualWidth - 24) / width, (area.ActualHeight - 16) / height));
                if (fit > 0) { width *= fit; height *= fit; }
                image.Width = width; image.Height = height;
            }
            image.Margin = new Thickness(12, 8, 12, 8);
            AutomationProperties.SetName(image, e.Text("summary"));
            try { File.Delete(file); } catch (IOException) { }
        }
        else image.Source = null;
        if (ask) AskChartNote.Text = note; else { sqlChartNote = note; if (SqlChartToggle.IsChecked == true) SqlMessage.Text = note; }
    }

    private void OnAskResized(object sender, SizeChangedEventArgs e)
    {
        // The conversation is a column in the middle, as wide as reads well.
        Turns.Width = Math.Max(200, Math.Min(860, AskScroll.ActualWidth - 48));
    }

    private void OnSqlChartToggled(object sender, RoutedEventArgs e) { sqlChartFor = ""; Render(); }
    private void OnAskChartToggled(object sender, RoutedEventArgs e) { askChartFor = ""; Core.Call("askChart", ("on", AskChartToggle.IsChecked == true)); Render(); }
    private void OnSqlResultResized(object sender, SizeChangedEventArgs e) { if (SqlChartToggle.IsChecked == true) Render(); }
    private void OnAskResultResized(object sender, SizeChangedEventArgs e) { if (AskChartToggle.IsChecked == true) Render(); }

    // MARK: what is done in the window

    // The commands of the editor (SqlEditor.cs has their keys): Run and Run All, Cancel, Format SQL and when it formats by itself.
    private void OnRun(object sender, RoutedEventArgs e) { if (RunText.Text == "Cancel") Core.Call("cancel"); else editor.Run(false); editor.FocusBox(); }
    private void OnRunAll(object sender, RoutedEventArgs e) { editor.Run(true); editor.FocusBox(); }
    private void OnRunPending(object sender, RoutedEventArgs e) { Core.Call("runPending"); editor.FocusBox(); }
    private void OnLivePreview(object sender, RoutedEventArgs e) { Core.Call("editorSet", ("livePreview", LiveToggle.IsChecked == true)); editor.FocusBox(); }
    private void OnFormat(object sender, RoutedEventArgs e) { editor.Format(false); editor.FocusBox(); }
    private void OnFormatAll(object sender, RoutedEventArgs e) { editor.Format(true); editor.FocusBox(); }
    private void OnAutoFormat(object sender, RoutedEventArgs e) { Core.Call("editorSet", ("autoFormat", (string)((FrameworkElement)sender).Tag)); editor.FocusBox(); }
    private void OnFormatPasted(object sender, RoutedEventArgs e) { Core.Call("editorSet", ("formatOnPaste", FormatPasted.IsChecked)); editor.FocusBox(); }
    private void OnClosePairs(object sender, RoutedEventArgs e) { Core.Call("editorSet", ("autoClose", ClosePairs.IsChecked)); editor.FocusBox(); }

    private void OnFormatMenuOpening(object sender, object e)
    {
        var settings = Core.Call("state").Part("editor")!.Value;
        var mode = settings.Text("autoFormat");
        foreach (var item in new[] { FormatTyping, FormatEnd, FormatRun, FormatNever }) item.IsChecked = (string)item.Tag == mode;
        FormatPasted.IsChecked = settings.Flag("formatOnPaste");
        ClosePairs.IsChecked = settings.Flag("autoClose");
    }

    private void OnAddTab(TabView sender, object args) { Core.Call("newTab"); editor.FocusBox(); }
    private void OnCloseTab(TabView sender, TabViewTabCloseRequestedEventArgs args) => Core.Call("closeTab", ("index", sender.TabItems.IndexOf(args.Tab)));
    private void OnTabSelected(object sender, SelectionChangedEventArgs e) { if (!rendering && Tabs.SelectedIndex >= 0) Core.Call("selectTab", ("index", Tabs.SelectedIndex)); }

    private void OnAsk(object sender, RoutedEventArgs e) => Ask();
    private void OnAskKey(object sender, KeyRoutedEventArgs e) { if (e.Key == VirtualKey.Enter) { e.Handled = true; Ask(); } }

    private void Ask()
    {
        if (AskButtonText.Text == "Stop") { Core.Call("askCancel"); return; }
        if (Core.Call("ask", ("text", AskInput.Text)).Flag("asked")) AskInput.Text = "";
    }

    private async void OnModeSelected(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        if (rendering || closed) return;
        var target = sender.SelectedItem == ModeAsk ? "ask" : sender.SelectedItem == ModeTerminal ? "terminal" : "sql";
        if (target == mode) return;
        var question = Core.Call("modeQuestion", ("to", target));
        if (question.Text("title").Length > 0)
        {
            var dialog = new ContentDialog
            {
                XamlRoot = Root.XamlRoot, Title = question.Text("title"), Content = new TextBlock { Text = question.Text("text"), TextWrapping = TextWrapping.Wrap },
                PrimaryButtonText = question.Text("confirm"), CloseButtonText = "Cancel", DefaultButton = ContentDialogButton.Close,
            };
            if (await dialog.ShowAsync() != ContentDialogResult.Primary) { Render(); return; }
        }
        Core.Call("switchMode", ("to", target));
    }

    private void SwitchTo(string target)
    {
        Modes.SelectedItem = target == "ask" ? ModeAsk : target == "terminal" ? ModeTerminal : ModeSql;
    }

    private async void ChooseFile()
    {
        var picker = new FileOpenPicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary };
        WinRT.Interop.InitializeWithWindow.Initialize(picker, handle);
        picker.FileTypeFilter.Add("*");
        var files = await picker.PickMultipleFilesAsync();
        if (files.Count > 0) Core.Call("open", ("paths", files.Select(f => f.Path).ToArray()));
    }

    private void OnDragOver(object sender, DragEventArgs e)
    {
        if (!e.DataView.Contains(StandardDataFormats.StorageItems)) return;
        e.AcceptedOperation = DataPackageOperation.Copy;
        e.DragUIOverride.Caption = "Open in DUX";
    }

    private async void OnDrop(object sender, DragEventArgs e)
    {
        if (!e.DataView.Contains(StandardDataFormats.StorageItems)) return;
        var items = await e.DataView.GetStorageItemsAsync();
        if (items.Count > 0) Core.Call("open", ("paths", items.Select(i => i.Path).ToArray()));
    }

    private void AddKeys()
    {
        void Key(VirtualKey key, VirtualKeyModifiers modifiers, Action action, bool editorOnly = true)
        {
            var accelerator = new KeyboardAccelerator { Key = key, Modifiers = modifiers };
            accelerator.Invoked += (_, args) => { action(); args.Handled = true; };
            Root.KeyboardAccelerators.Add(accelerator);
            if (editorOnly) editorKeys.Add(accelerator);
        }
        Key(VirtualKey.Number1, VirtualKeyModifiers.Control, () => SwitchTo("ask"), false);
        Key(VirtualKey.Number2, VirtualKeyModifiers.Control, () => SwitchTo("sql"), false);
        Key(VirtualKey.Number3, VirtualKeyModifiers.Control, () => SwitchTo("terminal"), false);
        Key(VirtualKey.T, VirtualKeyModifiers.Control, () => { if (mode != "sql") SwitchTo("sql"); Core.Call("newTab"); });
        Key(VirtualKey.W, VirtualKeyModifiers.Control, () => { if (mode == "sql") Core.Call("closeTab"); });
        Key(VirtualKey.O, VirtualKeyModifiers.Control, ChooseFile);
        Key(VirtualKey.N, VirtualKeyModifiers.Control, () => Core.Call("newWindow"));
        Key(VirtualKey.F6, VirtualKeyModifiers.None, () =>
        {
            // Between the panes of the mode: the editor and its result; the question and the conversation's result.
            var focus = FocusManager.GetFocusedElement(Root.XamlRoot);
            if (mode == "sql") { if (ReferenceEquals(focus, editor.Box)) sqlGrid.Focus(FocusState.Keyboard); else editor.Box.Focus(FocusState.Keyboard); }
            else if (mode == "ask") { if (ReferenceEquals(focus, AskInput)) askGrid.Focus(FocusState.Keyboard); else AskInput.Focus(FocusState.Keyboard); }
        });
        Root.KeyboardAcceleratorPlacementMode = KeyboardAcceleratorPlacementMode.Hidden;
    }

    // MARK: the window itself

    /// <summary>The editor as high as it was left, and never so high that its result has no room.</summary>
    private void FitEditor()
    {
        var room = SqlView.ActualHeight - 150;
        if (room <= 0) return;
        EditorRow.Height = new GridLength(Math.Max(60, Math.Min(editorHeight, room * 0.7)));
    }

    /// <summary>The buttons of the window's corner are drawn by the system, in the colours it is given: the theme's.</summary>
    private void CaptionButtons()
    {
        var dark = Root.ActualTheme == ElementTheme.Dark;
        var bar = AppWindow.TitleBar;
        var ink = dark ? Microsoft.UI.Colors.White : Microsoft.UI.Colors.Black;
        bar.ButtonForegroundColor = ink;
        bar.ButtonHoverForegroundColor = ink;
        bar.ButtonPressedForegroundColor = ink;
        bar.ButtonInactiveForegroundColor = dark ? Windows.UI.Color.FromArgb(255, 0x9A, 0x9A, 0x9A) : Windows.UI.Color.FromArgb(255, 0x6E, 0x6E, 0x6E);
        bar.ButtonBackgroundColor = Microsoft.UI.Colors.Transparent;
        bar.ButtonInactiveBackgroundColor = Microsoft.UI.Colors.Transparent;
        bar.ButtonHoverBackgroundColor = dark ? Windows.UI.Color.FromArgb(0x26, 255, 255, 255) : Windows.UI.Color.FromArgb(0x1A, 0, 0, 0);
        bar.ButtonPressedBackgroundColor = dark ? Windows.UI.Color.FromArgb(0x1A, 255, 255, 255) : Windows.UI.Color.FromArgb(0x10, 0, 0, 0);
    }

    /// <summary>The mode switch sits in the title bar: clicks on it are its own, not the title bar's.</summary>
    private void PassModesThrough()
    {
        if (Root.XamlRoot == null || Modes.ActualWidth == 0) return;
        var scale = Root.XamlRoot.RasterizationScale;
        var origin = Modes.TransformToVisual(null).TransformPoint(new Windows.Foundation.Point(0, 0));
        var rect = new Windows.Graphics.RectInt32((int)(origin.X * scale), (int)(origin.Y * scale), (int)(Modes.ActualWidth * scale), (int)(Modes.ActualHeight * scale));
        InputNonClientPointerSource.GetForWindowId(AppWindow.Id).SetRegionRects(NonClientRegionKind.Passthrough, new[] { rect });
    }

    private void OnClosing(AppWindow sender, AppWindowClosingEventArgs args)
    {
        if (reallyClosing || closed) return;
        // The database is closed and the model's helper stopped first; the core says when that is done.
        args.Cancel = true;
        closed = true;
        Placement.Save(this, handle);
        AppWindow.Hide();
        Core.Call("close");
    }
}
