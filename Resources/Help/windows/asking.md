# Asking questions

In Ask you type a question about your data and get an answer with the numbers behind it. The answer is written by a model that runs on this computer ([The local model](help:model)); the numbers come from DuckDB, which runs the statements the model writes.

## A question {#question}

Type into the field at the bottom and press Return. While the answer is written, the line over the field says what is being done, and {{ui:Stop}} ends it (Esc does the same). A question that you send while another is answered waits its turn; you can take it back while it waits.

An answer has up to {{ask.seconds}} seconds, and each statement in it {{ask.statement-seconds}}.

## What an answer shows {#answer}

- **The query log**: the statements that were run, each with what came back. It is one line that opens with a click. {{menu:View > Hide Query Log in Ask}} decides whether it is folded as it comes.
- **Text**: what the model says about the result.
- **Results**: each as a table under the sentence it belongs to. {{ui:Chart}} shows a result as a chart ([Charts](help:charts)); the buttons beside it show the statement, copy it, and open it in the SQL editor.

The numbers in a table are DuckDB's. The sentences are the model's: read them against the table.

## Places on a map {#maps}

Ask where things are, "where are our stations?", "show the delivery areas on a map", and the answer shows the rows on a map of the world. The map is drawn by {{app}} from a map that comes with it: nothing is fetched while you look at it.

A result can go on the map when it has a GEOMETRY column, or a longitude and a latitude as two number columns. Points can have their names beside them and a size that follows a number. Drag the map to move it, hold Ctrl and turn the wheel to zoom, drag its lower edge to make it higher or lower; the buttons in its corner zoom, fit the shapes again, and open the map in a window of its own. Hold the pointer over a shape to read its name and position.

The rows are still there: switch {{ui:Map}} off under the map to see them. A result that could be shown on a map has the {{ui:Map}} switch also when the model did not draw one. When a result has no positions, the answer says so and shows the rows.

A map is drawn from up to {{map.rows}} rows; a line under it says when there are more.

## Changes {#changes}

The model only reads. When you ask for something that changes data, it proposes the statement, and nothing happens until you press {{ui:Run This}}.

## Asking again {#again}

The pencil beside a question lets you change it and ask again. That replaces this answer and the ones after it.

## Conversations {#conversations}

{{menu:File > New Tab}} begins a new conversation while Ask is in front. The earlier ones are in the list at the top right. Conversations are kept with the window: they are there again when the window comes back ([Your files](help:files#kept)).

## The start page {#start}

Before the first question, Ask shows where to begin: a place to drop files, a button to open them, and the sample data (the Palmer penguins) with questions to try.
