# The SQL editor

The SQL editor is where you write statements yourself. The text is at the top, the result under it; the bar between them can be dragged.

## Running {#running}

- {{menu:Query > Run}} runs the statement the cursor is in, or every statement the selection touches.
- {{menu:Query > Run All}} runs every statement of the tab, from the top.
- {{menu:Query > Cancel}} stops what is running.

A mark beside a statement shows that it was run. When a statement fails, the place is underlined and the message stands under the editor.

## Results {#results}

A result is a grid that reads rows as you scroll. A click on a column's head sorts by it. {{ui:Chart}} shows the result as a chart ([Charts](help:charts)).

A click selects a cell; Shift with a click or with the arrows, or a drag, selects a rectangle; a row's number selects the row and Ctrl+A everything. Ctrl+C copies what is selected, and the menu of the right mouse button copies it in other forms: {{ui:Copy with Column Names}}, {{ui:Copy as CSV}}, {{ui:Copy as Markdown}}, {{ui:Copy as SQL INSERT}} and, for one column, {{ui:Copy as IN (…) List}}. The line under the grid says what is selected, with the count, sum and average of its numbers. Drag the line between two column heads to make a column wider; a double click on it fits the column.

A double click on a cell, or Space, shows its value whole, with buttons to copy it ({{ui:Inspect Value}} in the menu).

A value that is a list, a struct or a map is a short summary in its cell. A click on it, or the Right arrow, folds it out under its row, one line for each item or field; a line that holds more folds out the same way. A long list shows its first fifty items and a line that shows more. The Left arrow folds it in again.

A geometry has a small drawing of its shape in its cell. A click on the drawing, or Space, opens a map under the row: drag it to move it, hold Ctrl and turn the wheel to zoom, drag its lower edge to make it higher; its buttons zoom, fit, and open it in a window of its own. {{ui:Show on Map}} in the grid's menu puts the geometries of all selected cells on one map. The map is drawn by {{app}} from a map of the world that comes with it; nothing is sent anywhere.

Every run leaves a card in the strip over the result. A click on a card shows that result again, and Esc in the grid goes back to the latest one; {{menu:Query > Show Older Result}}, {{menu:Query > Show Newer Result}} and {{menu:Query > Show Latest Result}} step through them. The menu of a card runs its statement again, copies its SQL, puts it into the editor, pins it (a pinned result stays when the others are cleared) or removes it. {{menu:Query > Clear Results}} removes all but the pinned ones. The earlier results are kept while the window is open.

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
