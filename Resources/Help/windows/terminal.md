# The terminal

Terminal mode runs the DuckDB command line client inside the window. It is the same program as `duckdb` in a console, with its dot commands, its history and its `.duckdbrc`.

## The database {#database}

The client opens the window's database. A database file can only be open in one program at a time, so the editor lets go of the file while the terminal is in front and opens it again when you switch to Ask or SQL. A database in memory cannot be handed over: for such a window the terminal starts a client with its own, separate database in memory, and the line at the top says so.

Leaving the terminal ends the client. If something is still running there, you are asked first; {{setting:General > Confirm before closing a running session}} in Settings turns the question off. You are asked the same when you close the window.

## Keys {#keys}

Everything you type goes to the client. Ctrl+C interrupts a statement. Only the shortcuts for the three modes ({{key:View > Ask}}, {{key:View > SQL}}, {{key:View > Terminal}}), F1, F10 and F11 are still handled by the window.

{{menu:File > New Terminal Window}} opens a new window that starts in the terminal. {{setting:General > Open new windows in}} in Settings chooses the mode in which every new window starts.

## The client's documentation {#documentation}

{{menu:Help > The Command Line Client}} opens the client's documentation in your browser.
