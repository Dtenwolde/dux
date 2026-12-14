// Small things the views share: the system's brushes and text styles by name, a box for code, a quiet button.
using System;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;

namespace Dux;

internal static class Ui
{
    public static readonly FontFamily Mono = new("Cascadia Mono, Consolas");

    public static Brush Brush(string name) => (Brush)Application.Current.Resources[name];
    public static Style Style(string name) => (Style)Application.Current.Resources[name];
    public static Brush Secondary => Brush("TextFillColorSecondaryBrush");
    public static Brush Tertiary => Brush("TextFillColorTertiaryBrush");

    public static TextBlock Caption(string text, Brush? brush = null) =>
        new() { Text = text, Style = Style("CaptionTextBlockStyle"), Foreground = brush ?? Secondary, TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center };

    public static FontIcon Icon(string glyph, double size = 14, Brush? brush = null)
    {
        var icon = new FontIcon { Glyph = glyph, FontSize = size };
        if (brush != null) icon.Foreground = brush;
        return icon;
    }

    /// <summary>A block of code or SQL: a quiet background, rounded, the text in the fixed-width font and selectable.</summary>
    public static Border CodeBox(string text, double size = 13, int maxLines = 0, string? automationId = null)
    {
        var block = new TextBlock { Text = text.Replace("\r\n", "\n").TrimEnd('\n'), FontFamily = Mono, FontSize = size, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true, LineHeight = size * 1.45 };
        if (maxLines > 0) { block.MaxLines = maxLines; block.TextTrimming = TextTrimming.CharacterEllipsis; }
        if (automationId != null) { AutomationProperties.SetAutomationId(block, automationId); AutomationProperties.SetName(block, text); }
        return new Border
        {
            Background = Brush("ControlFillColorDefaultBrush"), BorderBrush = Brush("ControlStrokeColorDefaultBrush"), BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(6), Padding = new Thickness(12, 8, 12, 9), Child = block, HorizontalAlignment = HorizontalAlignment.Left,
        };
    }

    /// <summary>A small button with a glyph before its words (the "SQL", "Copy", "Chart" of an answer).</summary>
    public static Button Small(string title, string? glyph, string id, Action action, string? tip = null)
    {
        var button = new Button { Padding = new Thickness(8, 3, 10, 4), MinHeight = 0 };
        Fill(button, title, glyph);
        Name(button, id, title);
        if (tip != null) ToolTipService.SetToolTip(button, tip);
        button.Click += (_, _) => action();
        return button;
    }

    public static void Fill(ContentControl button, string title, string? glyph)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        if (glyph != null) row.Children.Add(Icon(glyph, 12));
        if (title.Length > 0) row.Children.Add(new TextBlock { Text = title, Style = Style("CaptionTextBlockStyle"), VerticalAlignment = VerticalAlignment.Center });
        button.Content = row;
    }

    /// <summary>A line that looks like text and acts when clicked (a disclosure, a suggestion).</summary>
    public static Button Quiet(UIElement content, string id, string name, Action action)
    {
        var button = new Button
        {
            Content = content, Padding = new Thickness(4, 2, 6, 2), MinHeight = 0, BorderThickness = new Thickness(0),
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), HorizontalContentAlignment = HorizontalAlignment.Left,
        };
        Name(button, id, name);
        button.Click += (_, _) => action();
        return button;
    }

    public static void Name(DependencyObject element, string id, string name)
    {
        AutomationProperties.SetAutomationId(element, id);
        AutomationProperties.SetName(element, name);
    }

    public static void Copy(string text)
    {
        var package = new DataPackage();
        package.SetText(text);
        Clipboard.SetContent(package);
    }

    public static Windows.UI.Text.FontWeight SemiBold => FontWeights.SemiBold;
}
