# Privacy and security

Everything {{app}} does with your data happens on this computer. Your files, your questions and the answers are not sent anywhere. There is no account, no telemetry and no analytics: the app reports nothing about you or about how you use it, to anyone.

This page says exactly what stays here, what uses the network and when, and what the model may do.

## What stays on this computer {#local}

- **Your data.** DuckDB runs inside the app and reads your files where they are.
- **Your questions and the answers.** The model is a file on your disk, run by a helper program beside the app ([The local model](help:model)). The app talks to the helper over a connection that exists only inside this computer. The helper is started so that it cannot fetch anything.
- **Charts** are drawn by the app itself.
- **The documentation** the model can look things up in is part of the app, not fetched.
- **The sample data** comes with the app.
- **This help** comes with the app. It is shown by the app itself, not by a browser.

## What uses the network, and when {#network}

| What | When | Where to |
|---|---|---|
| The model download | When you press Download, Resume or Try Again | {{model.source}} |
| DuckDB extensions | When a query needs a core extension that is not installed, and when you install or update one | DuckDB's extension repository |
| Remote files and databases | When a statement names one | The server the statement names |
| Web pages | When you choose a documentation command in the menu or click a link to the web | Your browser opens them |

Nothing else does. This version does not look for updates: it never asks a server whether there is a newer one.

These requests carry what such a request always carries: your network address, and the name and version of the program asking. The model download says that it comes from {{app}}, with its version. DuckDB's own requests, for extensions and for remote files, say that they come from DuckDB, with its version and the kind of computer (the operating system and the processor), and from {{app}}, with its version; in the terminal, where DuckDB's command line client makes them, they name DuckDB alone. `PRAGMA user_agent` shows what is sent. They carry nothing about you, your data or your questions.

Each of these can be avoided:

- Do not download a model. The SQL editor and the terminal work without one.
- Switch off {{setting:Data > Install core extensions automatically when a query needs them}} in Settings.
- Do not run statements that name a web address or a storage service.

## Statements that reach the web {#remote}

DuckDB can read files from web addresses and from storage services, and can attach databases on servers. When a statement names such a place, DuckDB makes the request, and that server sees it. This is so for the statements you run in the SQL editor and the terminal.

It is also so for the model, in a narrower way: a statement of the model may read a single file from a web address that the statement names. It never queries a database on a server, and never lists the files of a remote place.

## What the model may do {#model}

- **It only reads.** Every statement the model writes is run by DuckDB in a read-only way and undone afterwards. A statement that would change data, write a file, change a setting, attach a database or install an extension is refused before it runs.
- **Changes are yours.** When you ask for a change, the statement is shown to you and runs only when you press {{ui:Run This}} ([Asking questions](help:asking#changes)).
- **It can read what you can read.** A statement of the model can name any file on this computer that your account may read, not only the files you gave it.
- **It is given no secrets.** The model's statements cannot list the secrets stored in DuckDB, and a statement with a password or a key in it is neither run nor proposed by the model.
- **It sees your data.** To answer, the model is shown the names of your tables and columns and rows of results. All of this stays on this computer.

## What is kept on this computer {#stored}

- `{{folder.support}}` holds the models you downloaded or imported.
- `{{folder.caches}}` holds what a window needs while it is open, and is emptied when the window closes. Unpacked archives are in a folder of the app's among your account's local application data, and go after a week without use.
- Your settings are in the app's preferences file, among your account's application data. Where the window was, and how wide its sidebar is, are kept beside the models.
- Extensions that DuckDB installs for the app's windows are in the folder `extensions` beside the program; the command line client in the terminal keeps its own in the folder `.duckdb` in your home folder.

Query tabs and conversations are not kept: they end with the window.

None of this is encrypted by the app. It relies on your Windows account, and on BitLocker or device encryption if you have switched it on.

## Where the app comes from {#updates}

A new version is a new installer, which you download and run yourself ([Updates](help:updates)).
