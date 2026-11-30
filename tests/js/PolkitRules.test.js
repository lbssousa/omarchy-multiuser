// Run with: node --test tests/js/
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const RULES = path.join(__dirname, "../../polkit/10-omarchy-multiuser.rules")
const NO = "no"

// polkitd's JavaScript environment, as far as the rules file uses it.
function loadRules() {
  const rules = []
  const polkit = {
    Result: { NO, YES: "yes", AUTH_ADMIN: "auth_admin", NOT_HANDLED: null },
    addRule: (fn) => rules.push(fn),
  }
  vm.runInNewContext(fs.readFileSync(RULES, "utf8"), { polkit })
  return (actionId, details, groups, who = {}) => {
    const action = { id: actionId, lookup: (k) => details[k] }
    const subject = {
      isInGroup: (g) => groups.includes(g),
      user: who.user ?? "someone",
      local: who.local ?? true,
      active: who.active ?? true,
    }
    for (const rule of rules) {
      const result = rule(action, subject)
      if (result !== undefined && result !== null) return result
    }
    return null
  }
}

const EXEC = "org.freedesktop.policykit.exec"
const BROWSER = { program: "/usr/bin/omarchy-theme-set-browser-policy" }

test("browser policy refused to users outside wheel", () => {
  const decide = loadRules()
  assert.equal(decide(EXEC, BROWSER, ["omarchy-users"]), NO)
  assert.equal(decide(EXEC, BROWSER, []), NO)
})

test("administrators fall through to polkit's own rules", () => {
  const decide = loadRules()
  assert.equal(decide(EXEC, BROWSER, ["wheel", "omarchy-users"]), null)
})

test("other programs and actions are left alone", () => {
  const decide = loadRules()
  assert.equal(decide(EXEC, { program: "/usr/bin/omarchy-theme-set-browser-policy-x" }, []), null)
  assert.equal(decide(EXEC, { program: "/usr/share/omarchy/bin/omarchy-update" }, []), null)
  assert.equal(decide("org.freedesktop.timedate1.set-timezone", BROWSER, []), null)
})

const FIDO2 = "org.omarchy-multiuser.fido2-authfile"

test("FIDO2 authfile action only for wheel and omarchy-users", () => {
  const decide = loadRules()
  assert.equal(decide(FIDO2, {}, []), NO)
  assert.equal(decide(FIDO2, {}, ["users"]), NO)
  assert.equal(decide(FIDO2, {}, ["omarchy-users"]), null)
  assert.equal(decide(FIDO2, {}, ["wheel"]), null)
})

const GREETER = { user: "greeter", local: true, active: true }
const POWER = [
  "org.freedesktop.login1.suspend",
  "org.freedesktop.login1.hibernate-multiple-sessions",
  "org.freedesktop.login1.reboot-multiple-sessions",
  "org.freedesktop.login1.power-off",
]

test("the login screen may suspend, reboot and shut down", () => {
  const decide = loadRules()
  for (const id of POWER) assert.equal(decide(id, {}, [], GREETER), "yes", id)
})

test("only the greeter's own local, active session", () => {
  const decide = loadRules()
  for (const id of POWER) {
    assert.equal(decide(id, {}, [], { user: "bob" }), null, id)
    assert.equal(decide(id, {}, [], { ...GREETER, local: false }), null, id)
    assert.equal(decide(id, {}, [], { ...GREETER, active: false }), null, id)
  }
})

test("the greeter gets nothing else", () => {
  const decide = loadRules()
  for (const id of [
    "org.freedesktop.login1.reboot-ignore-inhibit",
    "org.freedesktop.login1.lock-sessions",
    "org.freedesktop.login1.set-reboot-to-firmware-setup",
    "org.freedesktop.policykit.exec",
  ]) assert.equal(decide(id, { program: "/usr/bin/bash" }, [], GREETER), null, id)
})

const UNITS = "org.freedesktop.systemd1.manage-units"
const SWITCH = (unit, verb = "start") => ({ unit, verb })
const DESKTOP = { user: "bob", local: true, active: true }

test("people who log in here may start Switch user's login screen", () => {
  const decide = loadRules()
  for (const vt of [2, 3, 4, 5, 6]) {
    assert.equal(decide(UNITS, SWITCH(`omarchy-mu-greetd@${vt}.service`), ["omarchy-users"], DESKTOP), "yes", vt)
    assert.equal(decide(UNITS, SWITCH(`omarchy-mu-greetd@${vt}.service`), ["wheel"], DESKTOP), "yes", vt)
  }
})

test("only start, only those consoles, only from a local, active session of theirs", () => {
  const decide = loadRules()
  const unit = "omarchy-mu-greetd@3.service"
  for (const verb of ["stop", "restart", "reload", "kill"])
    assert.equal(decide(UNITS, SWITCH(unit, verb), ["wheel"], DESKTOP), null, verb)
  for (const other of [
    "omarchy-mu-greetd@1.service", "omarchy-mu-greetd@7.service", "omarchy-mu-greetd@3.service.d",
    "omarchy-mu-greetd@23.service", "greetd.service", "sshd.service", "xomarchy-mu-greetd@3.service",
  ]) assert.equal(decide(UNITS, SWITCH(other), ["wheel"], DESKTOP), null, other)
  assert.equal(decide(UNITS, SWITCH(unit), ["users"], DESKTOP), null, "not someone who logs in here")
  assert.equal(decide(UNITS, SWITCH(unit), ["wheel"], { ...DESKTOP, local: false }), null, "remote")
  assert.equal(decide(UNITS, SWITCH(unit), ["wheel"], { ...DESKTOP, active: false }), null, "in the background")
})

test("the login screen may go back to a desktop already running", () => {
  const decide = loadRules()
  assert.equal(decide("org.freedesktop.login1.chvt", {}, [], GREETER), "yes")
  assert.equal(decide("org.freedesktop.login1.chvt", {}, [], { user: "bob" }), null)
})

test("the login screen may stop its own switch greetd, and nothing else", () => {
  const decide = loadRules()
  const background = { ...GREETER, active: false }
  for (const vt of [2, 6]) {
    assert.equal(decide(UNITS, SWITCH(`omarchy-mu-greetd@${vt}.service`, "stop"), [], GREETER), "yes", vt)
    assert.equal(decide(UNITS, SWITCH(`omarchy-mu-greetd@${vt}.service`, "stop"), [], background), "yes", "from the background")
  }
  assert.equal(decide(UNITS, SWITCH("omarchy-mu-greetd@3.service", "stop"), [], { ...GREETER, local: false }), null, "remote")
  for (const verb of ["start", "restart", "kill"])
    assert.equal(decide(UNITS, SWITCH("omarchy-mu-greetd@3.service", verb), [], GREETER), null, verb)
  for (const unit of ["greetd.service", "omarchy-mu-greetd@1.service", "sshd.service"])
    assert.equal(decide(UNITS, SWITCH(unit, "stop"), [], GREETER), null, unit)
  // Nobody else gets to stop them.
  assert.equal(decide(UNITS, SWITCH("omarchy-mu-greetd@3.service", "stop"), ["wheel"], DESKTOP), null, "a desktop")
})
