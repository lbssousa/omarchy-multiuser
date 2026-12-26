// Run with: node --test tests/js/
// The lock's watch on fprintd's finger-present property (Omarchy #19537).
const test = require("node:test")
const assert = require("node:assert/strict")
const F = require("../../shell/lock/FingerprintModel.js")

const changed = (value) =>
  "/net/reactivated/Fprint/Device/0: org.freedesktop.DBus.Properties.PropertiesChanged " +
  "('net.reactivated.Fprint.Device', {'finger-present': <" + value + ">}, @as [])"

test("a finger landing and leaving are read from gdbus monitor's lines", () => {
  assert.equal(F.parseFingerPresent(changed("true")), true)
  assert.equal(F.parseFingerPresent(changed("false")), false)
})

test("any other line is not a finger status", () => {
  assert.equal(F.parseFingerPresent(""), null)
  assert.equal(F.parseFingerPresent(undefined), null)
  assert.equal(F.parseFingerPresent("Monitoring signals from all objects owned by net.reactivated.Fprint"), null)
  assert.equal(F.parseFingerPresent(
    "/net/reactivated/Fprint/Device/0: org.freedesktop.DBus.Properties.PropertiesChanged " +
    "('net.reactivated.Fprint.Device', {'scan-type': <'press'>}, @as [])"), null)
  // The property's name in a line that is no change of it.
  assert.equal(F.parseFingerPresent("'finger-present': <true>"), null)
})

test("a gdbus that keeps exiting backs off, up to a cap", () => {
  for (let n = 0; n <= F.MONITOR_RESTART_GRACE_EXITS; n++) {
    assert.equal(F.monitorRestartDelayMs(n), F.MONITOR_RESTART_BASE_MS)
  }
  assert.equal(F.monitorRestartDelayMs(F.MONITOR_RESTART_GRACE_EXITS + 1), F.MONITOR_RESTART_BASE_MS * 2)
  assert.equal(F.monitorRestartDelayMs(100), F.MONITOR_RESTART_CAP_MS)
})
