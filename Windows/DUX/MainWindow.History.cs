// The strip of earlier results over the SQL result (ResultStripBar.cs) in the window: where it stands, and what
// it needs of the editor and the grid.
using System;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace Dux;

public sealed partial class MainWindow
{
    private readonly ResultStripBar resultStrip = new();

    /// <summary>The strip stands at the head of the result's place, which begins under it while it is there.</summary>
    private void PlaceResultStrip()
    {
        if (SqlResultArea.Parent is not Grid around) return;
        Grid.SetRow(resultStrip, Grid.GetRow(SqlResultArea));
        around.Children.Add(resultStrip);
        resultStrip.Selection = () => (editor.Box.SelectionStart, editor.Box.SelectionLength);
        resultStrip.Insert = text =>
        {
            editor.FocusBox();
            editor.Box.SelectedText = text;
            editor.Box.Select(editor.Box.SelectionStart + editor.Box.SelectionLength, 0);
        };
        resultStrip.Changed = Render;
        // Escape in a result that is an earlier one goes back to the latest.
        sqlGrid.Escaped += () => { if (resultStrip.Visibility == Visibility.Visible) { Core.Call("historyView", ("index", -1)); Render(); } };
    }

    private void RenderResultStrip()
    {
        resultStrip.Refresh();
        var top = resultStrip.Visibility == Visibility.Visible ? ResultStripBar.BarHeight : 0;
        if (SqlResultArea.Margin.Top != top) SqlResultArea.Margin = new Thickness(0, top, 0, 0);
    }
}
