# Omarchy panel plugin — working skeleton and console components

A full-screen board summoned by a keybind. Copy this shape and modify.

## Files

`~/.config/omarchy/plugins/<id>/manifest.json`:

```json
{
  "schemaVersion": 1,
  "id": "huru.fleet",
  "name": "Fleet board",
  "version": "1.0.0",
  "author": "user",
  "license": "MIT",
  "description": "Full-screen board. Summon with: omarchy-shell shell toggle huru.fleet",
  "kinds": ["panel"],
  "entryPoints": { "panel": "Panel.qml" }
}
```

Enable it — a third-party plugin is inert until its id is referenced in
`~/.config/omarchy/shell.json`:

```json
"plugins": [ { "id": "user.weatherboard" }, { "id": "huru.fleet" } ]
```

Keybind in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + M", "Fleet board", "omarchy-shell shell toggle huru.fleet")
```

## Root skeleton (data + surface)

```qml
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root
  property var shell: null
  property var manifest: null
  property bool opened: false

  readonly property color ink: Commons.Color.foreground
  readonly property color dimInk: Qt.darker(root.ink, 1.45)
  readonly property color faintInk: Qt.darker(root.ink, 1.75)
  readonly property color accentInk: Commons.Color.accent
  readonly property color warnInk: Commons.Color.urgent
  readonly property color surface: Qt.darker(Commons.Color.background, 1.12)

  property int refreshMinutes: 2
  property var snapshot: null

  function open(payloadJson) { opened = true; root.refresh() }
  function close() { opened = false }
  function dismiss() {
    if (shell && typeof shell.hide === "function") shell.hide((manifest && manifest.id) || "huru.fleet")
    else close()
  }

  function refresh() {
    if (proc.running) return
    proc.command = ["python3", Quickshell.env("HOME") + "/.hermes/scripts/fleet-probe.py"]
    proc.running = true
  }

  Process {
    id: proc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) return
        try { root.snapshot = JSON.parse(raw) } catch (e) {}
      }
    }
  }

  Timer { interval: Math.max(1, root.refreshMinutes) * 60 * 1000; running: root.opened; repeat: true; onTriggered: root.refresh() }

  // live clock for a "probed at" stamp
  property double nowMs: Date.now()
  Timer { interval: 1000; running: root.opened; repeat: true; onTriggered: root.nowMs = Date.now() }

  OverlayWindow {
    id: overlay
    shown: root.opened
    WlrLayershell.namespace: "huru-fleet-board"

    Rectangle { anchors.fill: parent; color: root.surface }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: root.dismiss()

      Item {
        id: board
        anchors.fill: parent
        anchors.margins: Style.space(11)

        Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1;
          border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.28); radius: 0 }

        Column {
          id: boardColumn
          anchors.fill: parent; anchors.margins: Style.space(11); spacing: Style.space(9)
          // Bands are fractions of the space the fixed rows leave. Give the
          // remainder to the LAST band so nothing is a rounding error short.
          readonly property real fluid: Math.max(0, height - headerRow.height - ribbon.height - Style.space(9) * 4)
          Item { id: headerRow; width: parent.width; height: Style.space(26) /* masthead */ }
          Rectangle { id: ribbon; width: parent.width; height: Math.max(1, Style.space(2)) /* accent gradient */ }
          Item { id: heroBand; width: parent.width; height: Math.round(boardColumn.fluid * 0.42) /* cards */ }
          Item { id: midBand;  width: parent.width; height: Math.round(boardColumn.fluid * 0.23) /* table */ }
          Item { id: lastBand; width: parent.width
                 height: Math.max(0, boardColumn.fluid - heroBand.height - midBand.height) }
        }
      }
    }

    Text { anchors.centerIn: parent; visible: root.snapshot === null
      text: "ACQUIRING\u2026"; color: root.dimInk
      font.family: Style.font.family; font.pixelSize: Style.font.subtitle; font.letterSpacing: 3 }
  }

  // ---- components go here (see below)
}
```

## Reusable console components

Keep the retro-console look consistent by reusing these; all colours come from
the theme via `root.*`. Declare each as an inline component at the root of the
file (`component Name: Base { … }`) and reference ids declared on the root
(`root.ink`, `root.columnOffsets`).

**A hairlined framed panel with a letter-spaced title and right-aligned summary.**
Set `clip: true` so a card slightly too tall for its band clips at the frame
instead of spilling onto the panel below.

```qml
component PanelFrame: Rectangle {
  id: frame
  property string title: ""
  property string summary: ""
  clip: true
  color: "transparent"
  border.width: 1
  border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.22)
  radius: 0
  Text { anchors.left: parent.left; anchors.top: parent.top; anchors.margins: Style.space(9)
    text: frame.title; color: root.dimInk; font.family: Style.font.family
    font.pixelSize: Style.font.caption; font.bold: true; font.letterSpacing: 3 }
  Text { visible: frame.summary !== ""; anchors.right: parent.right; anchors.top: parent.top
    anchors.margins: Style.space(9); text: frame.summary; color: root.faintInk
    font.family: Style.font.family; font.pixelSize: Style.font.caption; font.letterSpacing: 1 }
}
```

**`Label ......... VALUE` line, and a pair of them side by side.**

```qml
component StatLine: Item {
  id: line
  property string label: ""
  property string value: ""
  width: parent.width
  height: Math.max(label.implicitHeight, val.implicitHeight) + Style.space(2)
  Text { id: label; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
    text: line.label; color: root.faintInk; font.family: Style.font.family
    font.pixelSize: Style.font.caption; font.letterSpacing: 2 }
  Text { id: val; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
    text: line.value; color: root.ink; font.family: Style.font.family
    font.pixelSize: Style.font.body; font.bold: true }
}

component StatPair: Row {
  id: pair
  property var items: []
  width: parent.width
  spacing: Style.space(6)
  Repeater {
    model: pair.items
    StatLine { required property var modelData
      width: (pair.width - pair.spacing) / 2
      label: modelData.label; value: modelData.value }
  }
}
```

**A 0..max gauge: label, ticked track, marker at `value`.** Good for memory / `/var`
percentages; the marker turns `urgent` at the top of the scale.

```qml
component TickScale: Item {
  id: gauge
  property string label: ""
  property real value: 0
  property real maxValue: 100
  property var stops: [50, 80, 90]
  property string tailLabel: ""
  width: parent.width
  height: Math.max(l.implicitHeight, t.implicitHeight, track.height) + Style.space(2)
  Text { id: l; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
    text: gauge.label; color: root.faintInk; font.family: Style.font.family
    font.pixelSize: Style.font.caption; font.letterSpacing: 2 }
  Text { id: t; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
    text: gauge.tailLabel; color: root.faintInk; font.family: Style.font.family
    font.pixelSize: Style.font.caption }
  Rectangle { id: track; anchors.left: l.right; anchors.leftMargin: Style.space(8)
    anchors.right: t.left; anchors.rightMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter; height: Math.max(1, Style.spacing.hairline)
    color: root.ink; opacity: 0.3 }
  Repeater { model: gauge.stops
    Rectangle { required property var modelData
      anchors.verticalCenter: track.verticalCenter
      x: track.x + track.width * (modelData / gauge.maxValue) - width / 2
      width: Math.max(1, Style.spacing.hairline); height: Style.space(6); color: root.ink; opacity: 0.45 } }
  Rectangle { anchors.verticalCenter: track.verticalCenter
    x: track.x + track.width * Math.max(0, Math.min(1, gauge.value / gauge.maxValue)) - width / 2
    width: Style.space(4); height: Style.space(10)
    color: gauge.value >= 90 ? root.warnInk : root.accentInk }
}
```

**A table row: text cells, or a bar cell.** Each cell is `{ w: <fraction>, text,
color, bold, align }` or `{ w, bar: { start: 0..1, end: 0..1, color, trough } }`.
Column geometry comes from each cell's own width fraction; offsets are cumulative.

```qml
function columnOffsets(cells) {
  var out = [], acc = 0
  for (var i = 0; i < cells.length; i++) { out.push(acc); acc += Number(cells[i].w || 0) }
  return out
}

component TableRow: Item {
  id: row
  property var cells: []
  property bool heading: false
  property real cellGap: Style.space(5)
  width: parent.width
  height: Style.space(16)
  readonly property var offsets: root.columnOffsets(row.cells)
  Rectangle { visible: row.heading; anchors.left: parent.left; anchors.right: parent.right
    anchors.bottom: parent.bottom; height: Math.max(1, Style.spacing.hairline); color: root.ink; opacity: 0.22 }
  Repeater {
    model: row.cells
    Item {
      id: cellItem
      required property var modelData
      required property int index
      readonly property var cell: modelData
      x: Math.round(row.offsets[index] * row.width)
      width: Math.round((cell.w === undefined ? 0 : cell.w) * row.width)
      height: row.height
      Text { visible: cellItem.cell.bar === undefined
        anchors.left: parent.left; anchors.right: parent.right; anchors.rightMargin: row.cellGap
        anchors.verticalCenter: parent.verticalCenter
        text: cellItem.cell.text === undefined ? "" : String(cellItem.cell.text)
        elide: Text.ElideRight
        horizontalAlignment: cellItem.cell.align === "right" ? Text.AlignRight : Text.AlignLeft
        color: cellItem.cell.color !== undefined ? cellItem.cell.color : (row.heading ? root.faintInk : root.ink)
        font.family: Style.font.family; font.pixelSize: Style.font.caption
        font.bold: cellItem.cell.bold === true || row.heading
        font.letterSpacing: row.heading ? 2 : 0 }
      Rectangle { id: cellBar; visible: cellItem.cell.bar !== undefined
        anchors.left: parent.left; anchors.right: parent.right; anchors.rightMargin: row.cellGap
        anchors.verticalCenter: parent.verticalCenter
        height: Math.max(2, Math.round(row.height * 0.44)); color: "transparent"
        border.width: cellItem.cell.bar !== undefined && cellItem.cell.bar.trough ? 1 : 0
        border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.18); radius: 0
        Rectangle { anchors.verticalCenter: parent.verticalCenter
          x: 1 + (cellItem.cell.bar.start) * Math.max(0, cellBar.width - 2)
          width: Math.max(2, (cellItem.cell.bar.end - cellItem.cell.bar.start) * Math.max(0, cellBar.width - 2))
          height: Math.max(2, cellBar.height - 2); radius: 0
          color: cellItem.cell.bar.color; opacity: 0.92 } }
    }
  }
}
```

## Band content patterns

- **`PanelFrame` per box**, laid out in a `Row` with `Repeater { model: root.items
  }` and each card `width: (band.width - gap*(n-1)) / Math.max(1, n)`, so the row
  fills the width for any count.
- **Tables** in a `PanelFrame`: title row + `Repeater` of `TableRow`, with
  `readonly property real rowHeight: height / Math.max(1, rows + 1)` so the
  heading and rows always divide the panel exactly.
- **Numbers scaled across a set** (e.g. a cold-to-warm tone by temperature, or a
  bar by load-per-core so a 20-core and a 4-core box compare fairly) read better
  than raw values; normalise against the set's own min/max.

## Checklist before calling it done

1. `qmllint -I /usr/share/omarchy/shell Panel.qml` is clean (ignore unresolved
   `qs.Commons`/`Quickshell` import warnings).
2. Plugin id is in `~/.config/omarchy/shell.json` `plugins[]`.
3. Keybind added to `~/.config/hypr/bindings.lua`.
4. `omarchy-shell shell summon <id>` (with session env) and a `grim` screenshot
   confirm the board renders with no text past its frames, checked on **every**
   monitor in the capture.
