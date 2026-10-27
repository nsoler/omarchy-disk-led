// Pure disk-activity math for the Disk LED widget, ported from the Rust
// disk-led app (model.rs), which follows Disk LED Pro's DiskLedController.
// Everything here is Qt-free so it can be unit tested under node
// (test/model.test.js); the QML owns timers, files, and drawing.

var SECTOR_BYTES = 512
var MIB = 1048576

var STYLES = {
  "Green/Red": { read: "#2ee04a", write: "#ff3b30", active: "#2ee04a" },
  "Green/Yellow": { read: "#2ee04a", write: "#ffc400", active: "#2ee04a" },
  "Yellow/Red": { read: "#ffc400", write: "#ff3b30", active: "#ffc400" },
  "Gray/Green": { read: "#9a9a9a", write: "#2ee04a", active: "#2ee04a" },
  "Gray/Yellow": { read: "#9a9a9a", write: "#ffc400", active: "#ffc400" },
  "Gray/Red": { read: "#9a9a9a", write: "#ff3b30", active: "#ff3b30" }
}
var STYLE_NAMES = ["Green/Red", "Green/Yellow", "Yellow/Red", "Gray/Green", "Gray/Yellow", "Gray/Red", "Custom"]
var DEFAULT_STYLE = "Green/Red"

// Kernel block devices that are never physical disks.
var VIRTUAL_DISK = /^(loop|ram|zram|nbd|dm-|md|sr|fd)/

// ---- Disk discovery

// Physical disks from `lsblk -J -o NAME,TYPE,MODEL,LABEL`, labelled the way
// the original labels them: "<volume names> (disk)", falling back to the
// model and then the bare kernel name.
function physicalDisks(lsblkJson) {
  var parsed
  try {
    parsed = JSON.parse(lsblkJson || "{}")
  } catch (e) {
    return []
  }
  var devices = parsed.blockdevices || []
  var disks = []
  for (var i = 0; i < devices.length; i++) {
    var dev = devices[i]
    if (dev.type !== "disk" || VIRTUAL_DISK.test(dev.name || "")) continue
    var labels = []
    collectLabels(dev.children || [], labels)
    labels.sort()
    var model = String(dev.model || "").trim()
    var title = labels.length > 0 ? labels.join(", ") : model
    disks.push({ name: dev.name, label: title ? title + " (" + dev.name + ")" : dev.name })
  }
  disks.sort(function(a, b) { return naturalCompare(a.name, b.name) })
  return disks
}

// Orders nvme2n1 before nvme10n1.
function naturalCompare(a, b) {
  var re = /(\d+)|(\D+)/g
  var pa = a.match(re) || [], pb = b.match(re) || []
  for (var i = 0; i < Math.min(pa.length, pb.length); i++) {
    if (pa[i] === pb[i]) continue
    var na = Number(pa[i]), nb = Number(pb[i])
    if (!isNaN(na) && !isNaN(nb)) return na - nb
    return pa[i] < pb[i] ? -1 : 1
  }
  return pa.length - pb.length
}

// Walks partitions and anything stacked on them (LUKS, LVM) for filesystem
// labels, so an encrypted root still names its disk.
function collectLabels(children, out) {
  for (var i = 0; i < children.length; i++) {
    var label = String(children[i].label || "").trim()
    if (label && out.indexOf(label) < 0) out.push(label)
    collectLabels(children[i].children || [], out)
  }
}

// ---- Sampling

// Cumulative bytes per device from /proc/diskstats: field 6 is sectors read,
// field 10 sectors written, always in 512-byte units.
function parseDiskstats(text) {
  var counters = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var f = lines[i].trim().split(/\s+/)
    if (f.length < 10) continue
    counters[f[2]] = { read: Number(f[5]) * SECTOR_BYTES, write: Number(f[9]) * SECTOR_BYTES }
  }
  return counters
}

// MiB/s between two readings. Counters that went backwards count as zero.
function rateBetween(prev, now, seconds) {
  var elapsed = seconds > 0 ? seconds : 1
  return {
    read: Math.max(0, now.read - prev.read) / MIB / elapsed,
    write: Math.max(0, now.write - prev.write) / MIB / elapsed
  }
}

function sumRates(rates) {
  var total = { read: 0, write: 0 }
  for (var name in rates) {
    total.read += rates[name].read
    total.write += rates[name].write
  }
  return total
}

// Writes win ties, as in the original.
function direction(rate) {
  if (rate.read + rate.write <= 0) return "idle"
  return rate.write >= rate.read ? "write" : "read"
}

// Animation frames to blink for a rate in MiB/s.
function blinkCount(rate) {
  if (rate < 0.1) return 0
  if (rate < 1) return 2
  if (rate < 10) return Math.floor(rate + 4)
  return Math.floor(rate + 8)
}

// ---- Blink state machines

function litRole(dir, distinguish) {
  if (!distinguish) return "active"
  return dir === "read" ? "read" : "write"
}

function newLed() {
  return { count: 0, on: false, direction: "idle" }
}

function updateLed(led, rate) {
  led.count = blinkCount(rate.read + rate.write)
  led.direction = direction(rate)
}

// Single combined LED: lit on even counts, dark on odd ones.
function tickSingle(led, distinguish) {
  if (led.count <= 0) return "idle"
  var role = led.count % 2 === 0 ? litRole(led.direction, distinguish) : "idle"
  led.count -= 1
  return role
}

// One LED per disk. Returns true when any LED changed.
function tickMulti(leds) {
  var changed = false
  for (var name in leds) {
    var led = leds[name]
    if (led.count > 0) {
      led.on = led.count % 2 === 0
      led.count -= 1
      changed = true
    } else if (led.on) {
      led.on = false
      changed = true
    }
  }
  return changed
}

function multiRole(leds, name, distinguish) {
  var led = leds[name]
  return led && led.on ? litRole(led.direction, distinguish) : "idle"
}

function animating(leds) {
  for (var name in leds) if (leds[name].count > 0 || leds[name].on) return true
  return false
}

// ---- Settings

function validColor(value) {
  return /^#[0-9a-fA-F]{6}$/.test(String(value || "").trim())
}

// The read/write/active colours for a style; Custom takes them from the
// widget's own settings and falls back to the default style per colour.
function palette(styleName, settings) {
  var base = STYLES[styleName] || STYLES[DEFAULT_STYLE]
  if (styleName !== "Custom") return base
  var s = settings || {}
  return {
    read: validColor(s.readColor) ? s.readColor : base.read,
    write: validColor(s.writeColor) ? s.writeColor : base.write,
    active: validColor(s.activeColor) ? s.activeColor : base.active
  }
}

function nextStyle(current, step) {
  var i = STYLE_NAMES.indexOf(current)
  if (i < 0) i = 0
  var n = STYLE_NAMES.length
  return STYLE_NAMES[((i + step) % n + n) % n]
}

// Cycles "" (all disks) -> each disk -> "".
function nextMonitorDisk(disks, current) {
  var names = [""].concat(disks.map(function(d) { return d.name }))
  var i = names.indexOf(current)
  return names[(i + 1) % names.length]
}

function formatRate(rate) {
  return "R " + rate.read.toFixed(1) + "  W " + rate.write.toFixed(1) + " MiB/s"
}

if (typeof module !== "undefined") {
  module.exports = {
    STYLES: STYLES,
    STYLE_NAMES: STYLE_NAMES,
    physicalDisks: physicalDisks,
    parseDiskstats: parseDiskstats,
    rateBetween: rateBetween,
    sumRates: sumRates,
    direction: direction,
    blinkCount: blinkCount,
    newLed: newLed,
    updateLed: updateLed,
    tickSingle: tickSingle,
    tickMulti: tickMulti,
    multiRole: multiRole,
    animating: animating,
    palette: palette,
    nextStyle: nextStyle,
    nextMonitorDisk: nextMonitorDisk,
    formatRate: formatRate
  }
}
