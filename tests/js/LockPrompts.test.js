// Run with: node --test tests/js/
//
// The lock screen's password conversation (shell/lock/Service.qml), run from the
// QML's own functions and passwordPam handlers in a plain JS context: each PAM
// prompt gets one answer, and a prompt asked again in one attempt fails it
// (omacom/omarchy#22053).
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const qml = fs.readFileSync(path.join(__dirname, "../../shell/lock/Service.qml"), "utf8")

function fn(name) {
  const m = qml.match(new RegExp(`\\n  function ${name}\\([^)]*\\) \\{[\\s\\S]*?\\n  \\}`))
  assert.ok(m, `function ${name} in Service.qml`)
  return m[0]
}

// passwordPam's on<Signal> handlers, as functions of the context.
const pamBlock = qml.match(/PamContext \{\n    id: passwordPam\n[\s\S]*?\n  \}/)[0]
const handlers = Array.from(
  pamBlock.matchAll(/^    (on\w+): ([^\n]*\{\n[\s\S]*?^    \}|[^\n]+)/gm),
  ([, name, body]) => {
    const handler = /^(function\b|(\([^)]*\)|\w+)\s*=>)/.test(body) ? body : `function() { ${body} }`
    return `var ${name} = ${handler}`
  }
).join("\n")

const code = [
  "submitPassword", "respondToPasswordPrompt", "refusePasswordAttempt",
  "passwordAttemptRefused", "settlePasswordAttempt", "handlePasswordFailure"
].map(fn).join("\n") + "\n" + handlers

function lockScreen({ childAccount = false } = {}) {
  const ctx = {
    lockRequested: true,
    childAccount,
    authenticatingPassword: false,
    passwordAttemptPending: false,
    enteredPassword: "secret",
    pendingPassword: "",
    answeredPrompts: [],
    failedAttempts: 0,
    failureMessage: "",
    responses: [],
    aborted: 0,
    adultChecks: [],
    unlocked: 0,
    PamResult: { Success: 0, Failed: 1 },
    I18n: { t: () => ({ arg: (v) => `Failed (${v})` }), formatNumber: (n) => String(n) },
    runWake() {},
    unlockIfOnScreen: () => { ctx.unlocked += 1; ctx.authenticatingPassword = false },
    checkAdultPassword: (p) => ctx.adultChecks.push(p)
  }
  ctx.passwordPam = {
    active: false,
    responseRequired: false,
    message: "",
    start() { this.active = true; return true },
    respond: (value) => ctx.responses.push(value),
    abort() {
      ctx.aborted += 1
      this.active = false
      this.responseRequired = false
      // An abort may still report the conversation's end.
      ctx.onError?.(1)
    }
  }
  ctx.root = ctx
  vm.runInNewContext(code, ctx)
  // Quickshell emits the property change before the message signal.
  ctx.say = (text, responseRequired) => {
    if (!ctx.passwordPam.active) return
    const changed = ctx.passwordPam.responseRequired !== responseRequired
    ctx.passwordPam.message = text
    ctx.passwordPam.responseRequired = responseRequired
    if (changed) ctx.onResponseRequiredChanged?.()
    ctx.onPamMessage?.()
  }
  return ctx
}

const hello = [["Use the Linux Hello PIN for this device.", false], ["PIN: ", true]]

test("a prompt is answered once", () => {
  const s = lockScreen()
  s.submitPassword("secret")
  for (const m of hello) s.say(...m)
  assert.deepEqual(s.responses, ["secret"])
  assert.equal(s.failedAttempts, 0)
})

test("a prompt asked again fails the attempt once instead of replaying the secret", () => {
  const s = lockScreen()
  s.submitPassword("secret")
  for (const m of [...hello, ["Failed to authenticate with Hello PIN.", false], ...hello]) s.say(...m)
  assert.equal(s.responses.length, 1)
  assert.equal(s.aborted, 1)
  assert.equal(s.failedAttempts, 1, "the abort's onError finds the attempt settled")
  assert.equal(s.pendingPassword, "")
  assert.equal(s.authenticatingPassword, false)

  s.submitPassword("next secret")
  s.say("PIN: ", true)
  assert.equal(s.responses[1], "next secret", "a fresh attempt answers a prompt seen before")
  assert.equal(s.failedAttempts, 1)
})

test("different prompts in one attempt are each answered", () => {
  const s = lockScreen()
  s.submitPassword("secret")
  s.say("Password: ", true)
  s.say("PIN: ", true)
  assert.equal(s.responses.length, 2)
  assert.equal(s.failedAttempts, 0)
})

test("a child's refused password still goes to the administrator check", () => {
  const s = lockScreen({ childAccount: true })
  s.submitPassword("adult pass")
  s.say("Password: ", true)
  s.say("Password: ", true)
  assert.deepEqual(s.adultChecks, ["adult pass"])
  assert.equal(s.failedAttempts, 0)
  assert.equal(s.authenticatingPassword, true, "still checking")
})

test("a completed attempt unlocks, and a refused one fails", () => {
  const s = lockScreen()
  s.submitPassword("secret")
  s.say("Password: ", true)
  s.onCompleted(s.PamResult.Success)
  assert.equal(s.unlocked, 1)

  s.submitPassword("wrong")
  s.say("Password: ", true)
  s.onCompleted(s.PamResult.Failed)
  s.onError(1)
  assert.equal(s.failedAttempts, 1)
})
