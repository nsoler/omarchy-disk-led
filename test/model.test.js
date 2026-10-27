// Run with: node test/model.test.js
const assert = require('assert')
const M = require('../Model.js')

// Blink thresholds match the original (and the Rust port).
assert.strictEqual(M.blinkCount(0), 0)
assert.strictEqual(M.blinkCount(0.09), 0)
assert.strictEqual(M.blinkCount(0.1), 2)
assert.strictEqual(M.blinkCount(0.99), 2)
assert.strictEqual(M.blinkCount(1), 5)
assert.strictEqual(M.blinkCount(9.9), 13)
assert.strictEqual(M.blinkCount(10), 18)
assert.strictEqual(M.blinkCount(100.5), 108)

// MiB/s, with counter resets clamped and writes winning ties.
const r = M.rateBetween({ read: 0, write: 0 }, { read: 2 << 20, write: 4 << 20 }, 2)
assert.deepStrictEqual(r, { read: 1, write: 2 })
assert.strictEqual(M.direction(r), 'write')
assert.strictEqual(M.direction({ read: 1, write: 1 }), 'write')
assert.strictEqual(M.direction({ read: 2, write: 1 }), 'read')
const reset = M.rateBetween({ read: 10 << 20, write: 0 }, { read: 0, write: 0 }, 1)
assert.strictEqual(M.direction(reset), 'idle')

// /proc/diskstats: sectors are 512 bytes.
const stats = M.parseDiskstats(
  ' 259       0 nvme0n1 1000 0 2048 10 500 0 4096 20 0 30 30\n' +
  '   7       0 loop0 1 0 8 0 0 0 0 0 0 0 0\n')
assert.deepStrictEqual(stats.nvme0n1, { read: 2048 * 512, write: 4096 * 512 })
assert.ok(stats.loop0)

// lsblk: only physical disks, labelled from partitions and stacked volumes.
const lsblk = JSON.stringify({ blockdevices: [
  { name: 'loop0', type: 'loop' },
  { name: 'zram0', type: 'disk' },
  { name: 'sda', type: 'disk', model: 'Samsung SSD  ', children: [] },
  { name: 'nvme10n1', type: 'disk', model: 'X', children: [{ name: 'p1', label: 'Backup' }] },
  { name: 'nvme0n1', type: 'disk', model: 'WD', children: [
    { name: 'nvme0n1p1', type: 'part', label: 'EFI' },
    { name: 'nvme0n1p2', type: 'part', label: null, children: [
      { name: 'root', type: 'crypt', label: 'omarchy' }] }] },
  { name: 'sr0', type: 'rom' },
  { name: 'vda', type: 'disk' }
]})
assert.deepStrictEqual(M.physicalDisks(lsblk), [
  { name: 'nvme0n1', label: 'EFI, omarchy (nvme0n1)' },
  { name: 'nvme10n1', label: 'Backup (nvme10n1)' },
  { name: 'sda', label: 'Samsung SSD (sda)' },
  { name: 'vda', label: 'vda' }
])
assert.deepStrictEqual(M.physicalDisks('not json'), [])

// Single LED: lit on even counts, idle on odd, then idle.
const one = M.newLed()
M.updateLed(one, { read: 0.5, write: 0 })
assert.deepStrictEqual([M.tickSingle(one, true), M.tickSingle(one, true), M.tickSingle(one, true)], ['read', 'idle', 'idle'])
M.updateLed(one, { read: 0.5, write: 0 })
assert.strictEqual(M.tickSingle(one, false), 'active')

// Multi LED reports changes and settles.
const leds = { sda: M.newLed() }
M.updateLed(leds.sda, { read: 0, write: 0.5 })
assert.ok(M.tickMulti(leds))
assert.strictEqual(M.multiRole(leds, 'sda', true), 'write')
assert.ok(M.tickMulti(leds))
assert.strictEqual(M.multiRole(leds, 'sda', true), 'idle')
assert.ok(!M.tickMulti(leds))
assert.ok(!M.animating(leds))

// Settings helpers.
assert.strictEqual(M.palette('Custom', { readColor: '#123456', writeColor: 'bad' }).read, '#123456')
assert.strictEqual(M.palette('Custom', { writeColor: 'bad' }).write, M.STYLES['Green/Red'].write)
assert.strictEqual(M.palette('nonsense').read, M.STYLES['Green/Red'].read)
assert.strictEqual(M.nextStyle('Custom', 1), 'Green/Red')
assert.strictEqual(M.nextStyle('Green/Red', -1), 'Custom')
const disks = [{ name: 'nvme0n1' }, { name: 'sda' }]
assert.strictEqual(M.nextMonitorDisk(disks, ''), 'nvme0n1')
assert.strictEqual(M.nextMonitorDisk(disks, 'sda'), '')
assert.strictEqual(M.nextMonitorDisk(disks, 'gone'), '')

console.log('model tests passed')
