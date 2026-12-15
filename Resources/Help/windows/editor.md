# The SQL editor

The SQL editor is where you write statements yourself. The text is at the top, the result under it; the bar between them can be dragged.

## Running {#running}

- {{menu:Query > Run}} runs the statement the cursor is in, or every statement the selection touches.
- {{menu:Query > Run All}} runs every statement of the tab, from the top.
- {{menu:Query > Cancel}} stops what is running.

A mark beside a statement shows that it was run. When a statement fails, the place is underlined and the message stands under the editor.

## Results {#results}

A result is a grid that reads rows as you scroll. A click on a column's head sorts by it. {{ui:Chart}} shows the result as a chart ([Charts](help:charts)).

A value that is a list, a struct or a map is shown as DuckDB writes it, in one cell.

## Column statistics {#columns}

{{menu:View > Show Column Explorer}}, or {{ui:Columns}} over the editor, opens a panel beside the result with one card for each column: how many values are missing, how many are distinct, the range, the most common values and a small histogram. Click a card to select its column. The panel needs room: in a narrow window it goes, and comes back when the window is wider.

## Formatting {#format}

{{menu:Query > Format SQL}} lays out the statement of the cursor, or those of the selection; {{menu:Query > Format All SQL}} the whole tab. The editor can also format by itself: while you type, when a statement ends, or when it is run. The menu of the {{ui:Format}} button and [Settings](help:settings#sql-editor) choose when, and how keywords are written.

## Editing {#editing}

- Brackets and quotes bring their partner as you type them, if you leave that switched on.
- Ctrl+/ makes the line a comment, or the comment a line again.
- Tab and Shift+Tab move the selected lines in or out.
- Alt+Down and Alt+Up go to the next or the previous statement; {{menu:Query > Select Statement}} selects the one the cursor is in.
- {{menu:Edit > Find > Find…}} and {{menu:Edit > Find > Replace…}} open the find bar; F3 and Shift+F3 go to the next and the previous place.
- {{menu:View > Bigger}} and {{menu:View > Smaller}} change the size of the text; {{menu:View > Default Size}} takes it back.

## Tabs {#tabs}

{{menu:File > New Tab}} opens a query tab, {{menu:File > Close Tab}} closes it, and {{menu:File > Reopen Closed Query Tab}} brings the last closed one back. {{menu:Query > Rename Query Tab…}} names a tab. {{menu:Query > Show Next Query Tab}} and {{menu:Query > Show Previous Query Tab}} go through them. Tabs end with the window: they are not kept between launches on Windows yet.

## The sidebar {#sidebar}

The sidebar lists databases, schemas, tables, views and columns. A click on a table shows its summary in a tab; a double click, or Return, queries it. The right mouse button has more: query in a new tab, copy the name, copy a SELECT statement.
