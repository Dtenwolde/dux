using System.Linq;
using System.Runtime.InteropServices;
using Microsoft.UI.Xaml;

namespace Dux;

public partial class App : Application
{
    private Window? window;
    /// The app's identity on the task bar: its windows are one group, and the Start menu's shortcut (which carries the same name) is theirs.
    public const string Identity = "DuckDB.DUX";
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] private static extern int SetCurrentProcessExplicitAppUserModelID(string id);

    public App() { SetCurrentProcessExplicitAppUserModelID(Identity); InitializeComponent(); }
    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        window = new MainWindow(System.Environment.GetCommandLineArgs().Skip(1).ToArray());
        window.Activate();
    }
}
