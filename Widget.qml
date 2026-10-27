import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Disk activity light for the bar: one combined LED, or one per physical
// disk, that blinks faster and longer the harder the disk works.
//
// Left click cycles the monitored disk (all, then each disk), right click
// switches between one LED and one per disk, middle click toggles separate
// read/write colours, and scrolling walks the LED styles.
BarWidget {
  id: root
  moduleName: "nsoler.disk-led"

  readonly property bool showAllDisks: setting("showAllDisks", false)
  readonly property string monitorDisk: setting("monitorDisk", "")
  readonly property bool distinguish: setting("distinguishReadWrite", true)
  readonly property string styleName: setting("style", "Green/Red")
  readonly property var palette: Model.palette(styleName, settings)
  readonly property color idleColor: {
    var custom = setting("idleColor", "")
    return /^#[0-9a-fA-F]{6}$/.test(custom) ? custom : Commons.Color.muted
  }

  property var disks: []
  property var rates: ({})
  property var previous: ({})
  property real previousAt: 0
  property var single: Model.newLed()
  property var multi: ({})
  property var roles: ["idle"]

  function colorFor(role) {
    return role === "idle" ? idleColor : palette[role]
  }

  function monitoredRate() {
    if (monitorDisk !== "" && rates[monitorDisk]) return rates[monitorDisk]
    return Model.sumRates(rates)
  }

  function sample(text) {
    var now = Date.now()
    var elapsed = previousAt > 0 ? (now - previousAt) / 1000 : 1
    var counters = Model.parseDiskstats(text)
    var nextRates = {}
    var nextPrevious = {}
    for (var i = 0; i < disks.length; i++) {
      var name = disks[i].name
      var c = counters[name]
      if (!c) continue
      if (previous[name]) nextRates[name] = Model.rateBetween(previous[name], c, elapsed)
      nextPrevious[name] = c
    }
    previous = nextPrevious
    previousAt = now
    rates = nextRates

    for (var bsd in rates) {
      if (!multi[bsd]) multi[bsd] = Model.newLed()
      Model.updateLed(multi[bsd], rates[bsd])
    }
    Model.updateLed(single, monitoredRate())
    if (single.count > 0 || Model.animating(multi)) blink.start()
  }

  function frame() {
    var next
    if (showAllDisks) {
      Model.tickMulti(multi)
      next = disks.map(function(d) { return Model.multiRole(multi, d.name, root.distinguish) })
      if (!Model.animating(multi)) blink.stop()
    } else {
      next = [Model.tickSingle(single, distinguish)]
      if (single.count <= 0) blink.stop()
    }
    if (JSON.stringify(next) !== JSON.stringify(roles)) roles = next
  }

  function redraw() {
    roles = showAllDisks ? disks.map(function() { return "idle" }) : ["idle"]
  }

  function setDisks(found) {
    disks = found
    var kept = {}
    for (var i = 0; i < found.length; i++) if (multi[found[i].name]) kept[found[i].name] = multi[found[i].name]
    multi = kept
    redraw()
  }

  // Same write path as the clock's format cycling: applied locally first so
  // the click lands at once, then persisted to this entry in shell.json.
  function updateSetting(key, value) {
    var entry = { id: root.moduleName }
    for (var k in root.settings) if (k !== "id") entry[k] = root.settings[k]
    entry[key] = value
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function tooltip() {
    var lines = []
    if (disks.length === 0) return "Disk LED: no disks found"
    if (!showAllDisks) {
      var current = disks.filter(function(d) { return d.name === root.monitorDisk })
      lines.push("Monitoring " + (current.length ? current[0].label : "all disks") + "  ·  " + Model.formatRate(monitoredRate()))
    }
    for (var i = 0; i < disks.length; i++) {
      var r = rates[disks[i].name] || { read: 0, write: 0 }
      if (showAllDisks || monitorDisk === "" || disks[i].name === monitorDisk)
        lines.push(disks[i].label + "  " + Model.formatRate(r))
    }
    lines.push("Style: " + styleName + (distinguish ? ", read/write" : ""))
    return lines.join("\n")
  }

  onShowAllDisksChanged: redraw()
  onMonitorDiskChanged: Model.updateLed(single, monitoredRate())

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Byte counters, sampled once a second as in the original.
  FileView {
    id: diskstats
    path: "/proc/diskstats"
    printErrors: false
    onLoaded: root.sample(text())
  }

  Timer {
    interval: 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: diskstats.reload()
  }

  // Disks are rediscovered periodically so plugged-in drives show up.
  Process {
    id: lsblkProc
    command: ["lsblk", "-J", "-o", "NAME,TYPE,MODEL,LABEL"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var found = Model.physicalDisks(String(text || ""))
        if (JSON.stringify(found) !== JSON.stringify(root.disks)) root.setDisks(found)
      }
    }
  }

  Timer {
    interval: 10000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!lsblkProc.running) lsblkProc.running = true
  }

  // The 0.05 s animation frame. Runs only while something is blinking.
  Timer {
    id: blink
    interval: 50
    repeat: true
    onTriggered: root.frame()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.vertical ? -1 : leds.implicitWidth + Style.spaceReal(8) * 2
    fixedHeight: root.vertical ? leds.implicitHeight + Style.spaceReal(6) * 2 : -1
    tooltipText: root.tooltip()

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.updateSetting("monitorDisk", Model.nextMonitorDisk(root.disks, root.monitorDisk))
      else if (mouseButton === Qt.RightButton) root.updateSetting("showAllDisks", !root.showAllDisks)
      else if (mouseButton === Qt.MiddleButton) root.updateSetting("distinguishReadWrite", !root.distinguish)
    }

    onWheelMoved: function(delta) {
      root.updateSetting("style", Model.nextStyle(root.styleName, delta > 0 ? -1 : 1))
    }

    Grid {
      id: leds
      anchors.centerIn: parent
      columns: root.vertical ? 1 : Math.max(1, root.roles.length)
      spacing: Math.round(Style.bar.iconCanvas * 0.25)

      Repeater {
        // Counted rather than bound to the array, so a blink recolours the
        // existing LEDs instead of rebuilding them.
        model: root.roles.length

        // A small glossy LED: shaded body, darker rim, specular highlight.
        Rectangle {
          id: led
          readonly property color lit: root.colorFor(root.roles[index] || "idle")
          readonly property real diameter: Math.round(Style.bar.iconCanvas * (root.roles.length > 1 ? 0.6 : 0.75))
          width: diameter
          height: diameter
          radius: diameter / 2
          border.width: 1
          border.color: Qt.darker(lit, 1.9)
          gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.lighter(led.lit, 1.35) }
            GradientStop { position: 1.0; color: Qt.darker(led.lit, 1.2) }
          }

          Rectangle {
            x: parent.width * 0.22
            y: parent.height * 0.14
            width: parent.width * 0.38
            height: parent.height * 0.26
            radius: height / 2
            color: "white"
            opacity: 0.45
          }
        }
      }
    }
  }
}
