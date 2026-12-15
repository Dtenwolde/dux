# Your files

{{app}} reads your files where they are. Nothing is copied or uploaded.

## Giving files to a conversation {#ask}

Drop files or folders on the window while Ask is in front, or choose them with {{menu:File > Open…}}. Each is shown as a small label over the field; its x stops asking about it. The model is told what the files are and reads them with DuckDB.

CSV, Parquet, JSON and Excel files are read directly. A folder is looked through for such files.

## Archives {#archives}

A zip or tar archive is unpacked into a folder of the app's first, up to {{archive.files}} files and {{archive.size}}. The copies are removed when they have not been used for a week, and {{setting:Ask > Clear Unpacked Files}} in Settings removes them at once.

## In the SQL editor {#editor}

With the SQL editor in front, an opened data file becomes a query in a new tab, which is run. A SQL file opens as text in a tab.

## Databases {#databases}

A DuckDB database file opens in a window of its own. A database that is open already is not opened twice: its window comes forward. {{menu:File > Attach Database…}} attaches another database file to the window in front, read-only if you tick so; the sidebar lists what is attached, and the menu of a database there detaches it.

{{menu:File > New Window}} opens a window on a new, empty database that is not a file yet: a scratch database. It is in memory, and the window's name is Scratch 1, Scratch 2 and so on. {{menu:File > Save Database As…}} makes a file of it, and the window goes on with that file; for a window that has a file it writes a copy and goes on with the copy. {{menu:File > New Database File…}} starts with the file: it asks where, and a file that is there already goes to the Recycle Bin.

## From outside the app {#outside}

The installer makes {{app}} known to Windows for DuckDB database files (`.duckdb`, `.ddb`, `.db`), data files (`.csv`, `.tsv`, `.parquet`, `.json`, `.jsonl`, `.ndjson`, `.xlsx`) and SQL files (`.sql`): it is in **Open with** for them in the File Explorer. It does not make itself the default for any of them. That is yours to choose, with **Choose another app** there, or in the Default apps page of Windows' settings. Removing the app removes all of this.

A file that is opened this way, or given to `DUX.exe` on a command line, opens as it does from {{menu:File > Open…}}: a database in a window of its own, anything else in the window that was last in front. When the app is not open yet, it opens with that file.

{{menu:File > Open Recent}} lists the last files you opened, and so does the start page of Ask; {{ui:Clear Menu}} at its end forgets them. A file that is no longer there is not listed.

## What is kept {#kept}

When {{app}} opens, its windows are as you left them: each on its database, with its query tabs and their text, its conversations, the mode and the place on the screen. What you type is written down within a second or two, so it is there again even after the computer or the app stopped without warning. {{setting:General > When dux opens}} in Settings starts with a new window instead; {{menu:File > Reopen Windows from Last Session}} then brings the others back.

Tables are kept when the database is a file. A scratch database is in memory, so its tables end with its window; a window that comes back says so. With {{setting:Data > Keep scratch databases on disk between launches}} on, a new scratch database is a file of the app's and its tables come back too. Results are not kept: run the query again.

## Closing a window {#closing}

Closing the last window ends the app, and everything comes back the next time. Only when tables in memory would be lost does the app ask first, once: {{ui:Close}} closes and lets the tables go, {{ui:Save Database As…}} saves the database to a file you choose and then closes, and {{ui:Cancel}} leaves the window open.

Closing one window of several closes that window only. A window on a database file is closed without a question: its tabs are kept with the file and are there when you open it again. For a scratch window the app asks: {{ui:Keep for Later}} keeps its tabs for {{menu:File > Reopen Closed Window}}, which brings back the last {{closed.count}} windows you closed; {{ui:Discard}} forgets it. An empty scratch window is closed without a question.
