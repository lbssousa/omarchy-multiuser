import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd
import "Password.js" as Accounts
import "Power.js" as Power
import "Strings.js" as Strings

// omarchy-multiuser's login screen: Omarchy's own (default/splash/ui/greeter.qml)
// on Omarchy's window (Splash.qml), with the password alone finding the account.
// Enter tries it for whoever logged in last (OMARCHY_GREETER_USER), then for
// everyone else who can log in here (OMU_GREETER_ACCOUNTS), one greetd session
// after another, until one logs in. omarchy-mu-login-match, first in our PAM
// service, ends an attempt on the wrong account at once, so only a password that
// is nobody's counts as a failed login. The power keys sit at the bottom, by click
// or F key (Power.js; greeter.lua sends the keys here); Reboot and Shut down ask
// first, under the field: Enter confirms, Esc, typing or 10 seconds cancels.
//
// A password whose owner already has a desktop on this seat goes back to it
// rather than start a second one (greetd runs one session per console, so the
// first would be on another): that desktop's lock then asks again. As Switch user's
// login screen on a console of its own (OMU_GREETER_SWITCH), it closes on Escape
// with nothing typed, or after a minute unused, and that console closes with it.
ShellRoot {
  id: root

  readonly property var accounts: Accounts.candidates(
    Quickshell.env("OMARCHY_GREETER_USER") ?? "",
    (Quickshell.env("OMU_GREETER_ACCOUNTS") ?? "").split(" ")
  )
  // Omarchy's desktop session, which the automatic login starts too.
  readonly property var session: ["/usr/share/omarchy/default/splash/login-session"]

  readonly property bool switchMode: (Quickshell.env("OMU_GREETER_SWITCH") ?? "") === "1"
  readonly property string localeName: Quickshell.env("OMU_GREETER_LOCALE") ?? ""
  readonly property var powerCaps: {
    const caps = {}
    for (const id of (Quickshell.env("OMU_GREETER_POWER") ?? "").split(" ")) {
      if (id !== "") caps[id] = true
    }
    return caps
  }
  readonly property var powerActions: Power.available(powerCaps)

  // What Splash.qml reads from its shell.
  property string phase: "password"
  readonly property Password password: Password {
    editable: root.phase === "password"
  }
  property real progress: 0
  readonly property var colors: theme.colors
  readonly property string message: pendingPower
    ? Strings.t(localeName, pendingPower.confirm) + "  [Enter] " + Strings.t(localeName, "confirm")
      + "  [Esc] " + Strings.t(localeName, "cancel")
    : ""

  readonly property Layouts layouts: Layouts {
    layout: Quickshell.env("OMARCHY_SPLASH_XKBLAYOUT") ?? ""
    variant: Quickshell.env("OMARCHY_SPLASH_XKBVARIANT") ?? ""
    onIndexChanged: {
      switchLayout.command = ["hyprctl", "switchxkblayout", "all", String(index)]
      switchLayout.running = true
    }
  }

  Process {
    id: switchLayout
  }

  // The attempt under way: the password, the accounts still to try, and whether
  // this account's PAM conversation has had it.
  property string pending: ""
  property var queue: []
  property bool answered: false
  // The account being tried.
  property string trying: ""

  function dismiss() {
    if (pendingPower) {
      pendingPower = null
      return
    }
    if (switchMode && password.text === "" && phase === "password") {
      Qt.quit()
      return
    }
    password.clear()
  }

  // Switch user's login screen closes after a minute nobody touches it.
  Timer {
    id: unused
    interval: 60000
    running: root.switchMode && root.phase === "password"
    onTriggered: Qt.quit()
  }

  function submit() {
    if (pendingPower) {
      runPower(pendingPower)
      return
    }
    if (phase !== "password") return
    // An empty password would count a failed login against every account.
    if (password.text === "") return
    pending = password.take()
    queue = accounts.slice()
    phase = "progress"
    fakeProgress.restart()
    tryNext()
  }

  function tryNext() {
    if (queue.length === 0 || !Greetd.available) {
      refuse()
      return
    }
    const next = queue.slice()
    const user = next.shift()
    queue = next
    answered = false
    trying = user
    Greetd.createSession(user)
  }

  function refuse() {
    nextAccount.stop()
    pending = ""
    queue = []
    answered = false
    password.failed = true
    phase = "password"
    fakeProgress.stop()
    progress = 0
  }

  // Quickshell cancels a session that failed, and greetd answers the cancel.
  // Waiting lets that answer arrive while nothing is being configured, where a
  // Quickshell before 5c4f4c714 drops it as unexpected instead of taking it for
  // the next account's.
  Timer {
    id: nextAccount
    interval: 250
    onTriggered: root.tryNext()
  }

  function showPointer() {
    pointerOn.running = true
  }

  Process {
    id: pointerOn
    command: ["hyprctl", "eval", "hl.config({ cursor = { invisible = false } })"]
  }

  Connections {
    target: Greetd

    function onAuthMessage(message, error, responseRequired, echoResponse) {
      if (!responseRequired) return
      // PAM asks for the password once. Anything it asks after that (a new
      // password for an expired one, say) has no answer here.
      if (root.answered || root.pending === "") {
        Greetd.cancelSession()
        root.refuse()
        return
      }
      root.answered = true
      Greetd.respond(root.pending)
    }

    function onReadyToLaunch() {
      // Only after this account's PAM conversation has had the password. Anything
      // else is greetd's answer to an earlier cancel, which a Quickshell before
      // 5c4f4c714 ("discard responses to cancelled sessions") takes for this
      // session's success; greetd would refuse to start it anyway.
      if (!root.answered) {
        Greetd.cancelSession()
        root.refuse()
        return
      }
      root.pending = ""
      root.queue = []
      // Their desktop may already be running: look before starting one.
      sessions.running = true
    }

    // Not this account's password: the next one, a moment later.
    function onAuthFailure(message) {
      nextAccount.restart()
    }

    function onError(error) {
      console.warn("greetd:", error)
      root.refuse()
    }
  }

  // logind's sessions, read once the password has opened an account.
  Process {
    id: sessions
    command: ["loginctl", "list-sessions", "--json=short"]
    stdout: StdioCollector {
      id: sessionsOut
    }
    onExited: root.launchOrGoBack(sessionsOut.text)
  }

  // The desktop of the account the password opened, if it runs on this seat.
  function runningDesktop(text) {
    try {
      const list = JSON.parse(text)
      for (const s of list) {
        if (s.user === trying && s.seat === "seat0" && s.class === "user") return String(s.session)
      }
    } catch (e) {
    }
    return ""
  }

  function launchOrGoBack(text) {
    const running = runningDesktop(text)
    if (running === "") {
      Greetd.launch(root.session, [], true)
      return
    }
    Greetd.cancelSession()
    goBack.command = ["loginctl", "activate", running]
    goBack.running = true
  }

  Process {
    id: goBack
    onExited: {
      if (root.switchMode) {
        Qt.quit()
        return
      }
      root.phase = "password"
      root.progress = 0
      fakeProgress.stop()
    }
  }

  // --- Power -----------------------------------------------------------------

  // The action asking to be confirmed (Power.js), or null.
  property var pendingPower: null

  function power(fkey) {
    if (phase !== "password") return
    const action = Power.forFKey(powerCaps, fkey)
    if (!action) return
    if (action.confirm) {
      password.clear()
      pendingPower = action
      confirmTimeout.restart()
    } else {
      runPower(action)
    }
  }

  function runPower(action) {
    pendingPower = null
    const verbs = { suspend: "suspend", hibernate: "hibernate", reboot: "reboot", powerOff: "poweroff" }
    powerProcess.command = ["systemctl", verbs[action.id]]
    powerProcess.running = true
  }

  Process {
    id: powerProcess
  }

  Timer {
    id: confirmTimeout
    interval: 10000
    onTriggered: root.pendingPower = null
  }

  Connections {
    target: root.password
    function onTextChanged() {
      if (root.password.text !== "") root.pendingPower = null
    }
  }

  IpcHandler {
    target: "greeter"

    function power(fkey: int): void {
      root.power(fkey)
    }
  }

  // ---------------------------------------------------------------------------

  SplashColors {
    id: theme
    path: "/var/lib/omarchy/login/colors"
  }

  NumberAnimation {
    id: fakeProgress
    target: root
    property: "progress"
    from: 0
    to: 0.7
    duration: 15000
    easing.type: Easing.OutQuad
  }

  Variants {
    model: Quickshell.screens

    Splash {
      required property var modelData
      screen: modelData
      shell: root
    }
  }

  // The power keys along the bottom of each screen, over Omarchy's window.
  Variants {
    model: root.powerActions.length > 0 ? Quickshell.screens : []

    PanelWindow {
      required property var modelData
      screen: modelData

      anchors {
        left: true
        right: true
        bottom: true
      }
      implicitHeight: 56
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "omarchy-mu-greeter-power"
      color: "transparent"
      visible: root.phase === "password"

      Row {
        anchors.left: parent.left
        anchors.leftMargin: 32
        anchors.verticalCenter: parent.verticalCenter
        spacing: 28

        Repeater {
          model: root.powerActions

          Text {
            required property var modelData
            text: modelData.icon + " " + Strings.t(root.localeName, modelData.label) + " [F" + modelData.fkey + "]"
            textFormat: Text.PlainText
            font.pixelSize: 15
            color: root.pendingPower && root.pendingPower.id === modelData.id ? root.colors.accent : root.colors.foreground
            opacity: root.pendingPower && root.pendingPower.id !== modelData.id ? 0.5 : 0.8

            MouseArea {
              anchors.fill: parent
              anchors.margins: -6
              onClicked: {
                if (root.pendingPower && root.pendingPower.id === parent.modelData.id) {
                  root.runPower(root.pendingPower)
                } else {
                  root.power(parent.modelData.fkey)
                }
              }
            }
          }
        }
      }
    }
  }
}
