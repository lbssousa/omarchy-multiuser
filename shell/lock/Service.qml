import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "FingerprintModel.js" as FingerprintModel
import "LockActions.js" as LockActions

Item {
  id: root

  property var shell: null
  property var publishSessionLocked: null
  property string omarchyPath: ""

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")
  readonly property string currentBackgroundLink: stateHome + "/omarchy/current/background"

  property bool lockRequested: false
  property bool pendingSessionLock: false
  property bool authenticatingPassword: false
  property bool fingerprintAuthenticating: false
  // The reader has a finger and is matching it. pam_fprintd says nothing until
  // the verdict, and a match-on-chip reader (a Mac's Touch ID, behind its
  // Secure Enclave) takes a moment, so without this the touch looks ignored.
  property bool fingerprintScanning: false
  // The reader has just rejected a finger. pam_fprintd retries on its own,
  // so one wrong finger otherwise goes quietly back to waiting; only the
  // final lockout showed.
  property bool fingerprintRejected: false
  // Counts rejections, so each one is shown even when the next lands while
  // the last one's red is still up: the flag above doesn't change then.
  property int fingerprintRejectCount: 0
  // A finger on the reader, or the moment after a rejection, holds the idle
  // blank as a password check does: the countdown otherwise ran on through
  // the match and the retry, and the panel went dark under the finger.
  readonly property bool fingerprintHoldsDisplay: fingerprintScanning || fingerprintRejected
  // fprintd is watched while locked with a reader enrolled, even while the
  // displays are blanked, so a touch during an active attempt can wake the
  // panel and show the scan.
  readonly property bool fingerprintMonitoring: lockRequested && fingerprintConfigured
  property bool passwordPamConfigured: false
  property bool fingerprintConfigured: false
  property int fingerprintUnreachedStreak: 0
  property bool fingerprintAttemptReachedDevice: false
  property bool fingerprintAttemptFastError: false
  property double fingerprintAttemptPromptedAtMs: 0
  property double fingerprintLastNudgeMs: 0
  property double fingerprintLastSettleMs: 0
  property double fingerprintResumedAtMs: 0
  property int fingerprintProbeStreak: 0
  // While the lock has the displays off no new attempt starts, so the reader
  // isn't held awake all night; any wake starts it again.
  property bool fingerprintPaused: false
  // The sleep watch is stopped while paused, so a sleep seen after the
  // pre-suspend lock request is marked here instead.
  property bool fingerprintSleptWhilePaused: false
  // When the armed retry is due, so time spent blank counts toward it.
  property double fingerprintRetryDueMs: 0
  // The backoff the armed retry was set to; a wake shortens the timer to the
  // remaining wait, so the input guard reads the tier from here instead.
  property int fingerprintRetryBackoffMs: 0
  // Outputs the lock last saw, so only a display arriving counts as a wake.
  property int knownScreenCount: 0
  // When the shell started: a lock soon after is the one that comes up with
  // the session, on a panel still lighting up.
  readonly property double startedAtMs: Date.now()
  property bool previewVisible: false
  property string enteredPassword: ""
  property string pendingPassword: ""
  // passwordPam's onError and onCompleted can both fire for one attempt
  // (Omarchy 2f5ef897e); the first settles it and the other is ignored. Kept
  // apart from authenticatingPassword, which here stays on through the
  // on-screen check and a child account's administrator check.
  property bool passwordAttemptPending: false
  // Prompts already answered in this attempt.
  property var answeredPrompts: []
  property string failureMessage: ""
  property int failedAttempts: 0
  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  // The wallpaper file's mtime and size. The lock caches its wallpaper by
  // version, so a file overwritten in place must bump the version too.
  property string backgroundSignature: ""
  property string lastEvent: "init"
  property string lastEventAt: ""
  readonly property bool videoBackground: Util.isVideoPath(backgroundPath)
  // What the lock screen offers without unlocking (LockActions.js).
  property var lockActions: []
  // The action waiting for a confirmation, or null. Here rather than in the
  // view: each screen has its own, and all of them have to show the question.
  property var pendingLockAction: null
  // Left for the login screen: SDDM, or under greetd omarchy-mu-login-unlock from
  // its PAM stack, asks logind to unlock this session once the user has given it
  // their password there. Only then does the lock listen, so
  // logind's word never opens a lock nobody left through the login screen.
  property bool awaitingGreeterUnlock: false
  property double lastSwitchUserMs: 0
  // PAM said yes and the lock is asking whether this session is on screen.
  property bool unlockConfirming: false
  // A key that wakes the displays is only waking them, so it can't run anything.
  property bool displayBlanked: false
  property bool strandedLock: false
  property bool strandedLockResolved: false

  readonly property bool locked: lockRequested || sessionLock.locked || sessionLock.secure
  readonly property bool sessionLocked: locked || strandedLock
  function syncSessionLocked() {
    if (typeof publishSessionLocked === "function") publishSessionLocked(currentlyLocked() || strandedLock)
  }
  onSessionLockedChanged: syncSessionLocked()
  onLockRequestedChanged: syncSessionLocked()
  onPublishSessionLockedChanged: syncSessionLocked()

  // Decisions read the lock state afresh. A property binding that missed a change
  // notification once reported locked after an unlock, and a lock request before
  // suspend then took that for done and never locked the session.
  function currentlyLocked() {
    return lockRequested || sessionLock.locked || sessionLock.secure
  }
  readonly property bool authenticating: authenticatingPassword || fingerprintAuthenticating
  // A prompt clears the unavailable notice before the attempt finishes.
  readonly property bool fingerprintUnavailable: FingerprintModel.isUnavailable(fingerprintProbeStreak) || (fingerprintConfigured && (!fingerprintAttemptReachedDevice || fingerprintAttemptFastError) && FingerprintModel.isUnavailable(fingerprintUnreachedStreak))

  function realScreenCount() {
    var screens = Quickshell.screens || []
    var count = 0

    for (var i = 0; i < screens.length; i++) {
      var screen = screens[i]
      if (screen && screen.name && screen.width > 0 && screen.height > 0) count += 1
    }

    return count
  }

  function hasRealScreen() {
    return realScreenCount() > 0
  }

  function queueSessionLock() {
    pendingSessionLock = true
    if (!sessionLockStabilizeTimer.running) logEvent("lock-pending: screen-stabilizing")
    sessionLockStabilizeTimer.restart()
    if (!pendingSessionLockTimer.running) pendingSessionLockTimer.start()
  }

  function requestSessionLock() {
    if (!lockRequested || sessionLock.locked || sessionLock.secure) return
    if (sessionLockStabilizeTimer.running) return

    if (!hasRealScreen()) {
      if (!pendingSessionLock || lastEvent !== "lock-pending: no-real-screen") logEvent("lock-pending: no-real-screen")
      pendingSessionLock = true
      if (!pendingSessionLockTimer.running) pendingSessionLockTimer.start()
      return
    }

    pendingSessionLock = false
    pendingSessionLockTimer.stop()
    sessionLock.locked = true
  }

  // ext-session-lock outlives its client, and a restart carries no lock over, so
  // a session locked this early may be an orphan behind Hyprland's failsafe. It
  // may also be another shell's live lock, which Hyprland would let this one
  // take over and then strand on exit, so the helper answers undetermined while
  // another locker runs. Outputs are often still absent here, so ask until the
  // answer means something.
  function checkStrandedLock() {
    if (strandedLockResolved || strandedLockCheckProc.running) return

    // A lock this shell took is nobody's orphan.
    if (currentlyLocked()) {
      strandedLockResolved = true
      return
    }

    strandedLockCheckProc.running = true
  }

  function recoverStrandedLock() {
    if (!strandedLock || currentlyLocked() || !passwordPamConfigured) return

    strandedLock = false
    logEvent("lock-stranded: recovering")
    beginLock()
  }

  function refreshBackground() {
    if (!readlinkProc.running) readlinkProc.running = true
  }

  function refreshPoster() {
    if (!root.videoBackground) {
      root.videoPosterPath = ""
      return
    }
    if (posterProc.running) return
    posterProc.sourcePath = root.backgroundPath
    posterProc.running = true
  }

  function refreshFingerprintStatus() {
    if (!fingerprintCheckProc.running) fingerprintCheckProc.running = true
  }

  // Only definitive enrollment results may disable authentication.
  function applyFingerprintProbe(text) {
    var status = FingerprintModel.classifyProbe(text)
    if (status === "unknown") {
      if (fingerprintConfigured) return
      fingerprintProbeStreak += 1
      if (lockRequested) {
        fingerprintRecheckTimer.interval = FingerprintModel.retryDelayMs(fingerprintProbeStreak)
        fingerprintRecheckTimer.restart()
      }
      return
    }
    fingerprintProbeStreak = 0
    fingerprintRecheckTimer.stop()
    fingerprintConfigured = status === "yes"
    if (lockRequested && fingerprintConfigured) {
      // A pending retry already owns the next attempt.
      if (!fingerprintRetryTimer.running) startFingerprint()
    } else if (!fingerprintConfigured) {
      // abort() delivers no completion signal, so close the attempt here
      // too; settle returns before arming a retry while unconfigured.
      if (fingerprintPam.active) fingerprintPam.abort()
      settleFingerprintAttempt()
      fingerprintRetryTimer.stop()
    }
  }

  function logEvent(event) {
    lastEvent = event
    lastEventAt = new Date().toISOString()
    console.log("omarchy lock " + lastEventAt + " " + event)
  }

  function refreshLockActions() {
    if (!lockActionsProc.running) lockActionsProc.running = true
  }

  function requestLockAction(action) {
    if (!lockRequested || authenticatingPassword || !action) return
    runWake()
    if (action.confirm) {
      pendingLockAction = action
      lockActionTimeout.restart()
    } else {
      runLockAction(action)
    }
  }

  function cancelLockAction() {
    pendingLockAction = null
    lockActionTimeout.stop()
  }

  // Nothing typed stays in the field while the session is left unattended.
  function runLockAction(action) {
    cancelLockAction()
    if (!lockRequested || lockActionProc.running) return
    // Only from behind a lock the compositor confirmed, and only once.
    if (action.id === "switchUser" && (!sessionLock.secure || LockActions.switchUserSettling(Date.now(), lastSwitchUserMs))) return
    enteredPassword = ""
    failureMessage = ""
    if (action.id === "switchUser") {
      lastSwitchUserMs = Date.now()
      releaseFingerprint()
      awaitingGreeterUnlock = true
    }
    lockActionProc.command = ["omarchy-mu-lock-action", action.id]
    lockActionProc.running = true
  }

  // A session in the background has no business holding the reader: the next
  // user needs it. Coming back to this one wakes it, which starts it again.
  function releaseFingerprint() {
    pauseFingerprint()
    if (fingerprintPam.active) fingerprintPam.abort()
    settleFingerprintAttempt()
  }

  // An attempt started before leaving can finish after: a session opened behind
  // the login screen would be open to whoever comes straight back to its console.
  // The password stays "checking" until the answer, so nothing else starts.
  function unlockIfOnScreen() {
    if (unlockConfirming) return
    unlockConfirming = true
    unlockOnScreenCheck.running = true
  }

  function resetAuthenticationState() {
    cancelLockAction()
    unlockConfirming = false
    awaitingGreeterUnlock = false
    enteredPassword = ""
    pendingPassword = ""
    failureMessage = ""
    failedAttempts = 0
    authenticatingPassword = false
    fingerprintAuthenticating = false
    fingerprintScanning = false
    fingerprintRejected = false
    fingerprintRejectCount = 0
    fingerprintUnreachedStreak = 0
    fingerprintAttemptFastError = false
    fingerprintAttemptPromptedAtMs = 0
    fingerprintLastNudgeMs = 0
    fingerprintLastSettleMs = 0
    fingerprintResumedAtMs = 0
    fingerprintProbeStreak = 0
    fingerprintPaused = false
    fingerprintSleptWhilePaused = false
    fingerprintRecheckTimer.stop()
    fingerprintRetryTimer.stop()
    fingerprintReachTimer.stop()
    fingerprintResumeTimer.stop()
    fingerprintScanTimer.stop()
    fingerprintRejectTimer.stop()
    // Cleared before the abort, so an answer the abort brings is not taken.
    passwordAttemptPending = false
    if (passwordPam.active) passwordPam.abort()
    if (fingerprintPam.active) fingerprintPam.abort()
  }

  function beginLock() {
    if (!passwordPamConfigured) {
      logEvent("lock-denied: missing-pam")
      return false
    }

    resetAuthenticationState()
    lockRequested = true
    // The lock that comes up with the session (boot, login) appears while the
    // panel is still lighting up from the modeset.
    armBlankTimer(Date.now() - startedAtMs < idleBlankTimer.startupWindowMs ? idleBlankTimer.lightUpMs : 0)
    logEvent("lock-requested")
    queueSessionLock()

    Qt.callLater(function() {
      root.refreshBackground()
      root.refreshFingerprintStatus()
      root.refreshLockActions()
    })

    return true
  }

  function finishUnlock() {
    if (!root.currentlyLocked()) return

    lockRequested = false
    pendingSessionLock = false
    sessionLockStabilizeTimer.stop()
    pendingSessionLockTimer.stop()
    resetAuthenticationState()
    idleBlankTimer.stop()
    sessionLock.locked = false
    syncSessionLocked()
    logEvent("unlocked")
    runWake()
  }

  function armBlankTimer(delayMs) {
    var now = Date.now()
    var targetMs = delayMs || idleBlankTimer.idleMs
    if (idleBlankTimer.running && idleBlankTimer.armedAt > 0) {
      var elapsedMs = now - idleBlankTimer.armedAt
      if (elapsedMs > idleBlankTimer.interval + 2000) targetMs = Math.max(targetMs, idleBlankTimer.lightUpMs)
      else if (elapsedMs >= 0 && idleBlankTimer.interval - elapsedMs > targetMs) return
    }
    idleBlankTimer.interval = targetMs
    idleBlankTimer.armedAt = now
    idleBlankTimer.restart()
  }

  function runWake(delayMs) {
    // A panel the lock turned off takes seconds to light again (a DisplayPort
    // monitor about five, omacom/omarchy#19946): the short run-up would end
    // just as the picture appears.
    var wasBlanked = displayBlanked
    displayBlanked = false
    if (lockRequested && fingerprintPaused && fingerprintResumeTimer.running
        && FingerprintModel.spannedSleep(Date.now() - fingerprintResumeTimer.lastTickMs, fingerprintResumeTimer.interval)) {
      fingerprintResumeTimer.stop()
      fingerprintSleptWhilePaused = true
      delayMs = Math.max(delayMs || 0, idleBlankTimer.lightUpMs)
    }
    if (!wakeProcess.running) wakeProcess.running = true
    if (lockRequested) armBlankTimer(wasBlanked ? idleBlankTimer.lightUpMs : delayMs)
    resumeFingerprint()
    nudgeFingerprint()
  }

  // An attempt already running is left to finish under its own timeouts, so
  // a slow claim still completes; only the next one waits for a wake.
  function pauseFingerprint() {
    if (fingerprintPaused) return
    fingerprintPaused = true
    fingerprintRetryTimer.stop()
    clearFingerprintScan()
    clearFingerprintReject()
  }

  // The retry keeps whatever backoff was armed, counting the time spent blank,
  // so a failing reader still gets its idle window; after a sleep it recovers
  // at once, as the sleep watch does.
  // For what happens on its own, also behind the login screen: a resume, a screen
  // coming back. A key or a click only reaches a session on screen.
  function resumeFingerprintIfOnScreen() {
    if (fingerprintPaused && !fingerprintOnScreenCheck.running) fingerprintOnScreenCheck.running = true
  }

  // The wake sets the displays' brightness, which belong to whoever is using
  // the machine: behind the login screen it would light theirs.
  function wakeIfOnScreen() {
    if (!resumeWakeCheck.running) resumeWakeCheck.running = true
  }

  function runWakeIfOnScreen() {
    if (!lidWakeCheck.running) lidWakeCheck.running = true
  }

  function resumeFingerprint() {
    if (!fingerprintPaused) return
    fingerprintPaused = false
    if (fingerprintSleptWhilePaused) {
      fingerprintSleptWhilePaused = false
      noteFingerprintResumed()
      fingerprintRetryBackoffMs = FingerprintModel.MATCH_RETRY_MS
      fingerprintRetryTimer.interval = FingerprintModel.MATCH_RETRY_MS
    } else {
      fingerprintRetryTimer.interval = Math.max(FingerprintModel.MATCH_RETRY_MS, fingerprintRetryDueMs - Date.now())
    }
    if (lockRequested && fingerprintConfigured && !fingerprintAuthenticating) fingerprintRetryTimer.restart()
  }

  // A resume brings no input to wake the lock, so after a lock request the
  // panel and the reader come back once a sleep is seen; the blank countdown
  // then takes both away again if nothing else happens. The idle service
  // repeats the same request without sleeping, so the sleep has to be seen.
  function noteSleepRequested() {
    if (!lockRequested || !fingerprintPaused) return
    // logind holds a suspend for its inhibitor delay, at most 15 seconds here.
    fingerprintResumeTimer.ticksLeft = 20
    fingerprintResumeTimer.lastTickMs = Date.now()
    fingerprintResumeTimer.restart()
  }

  // User activity advances retries without recreating a busy retry loop.
  function nudgeFingerprint() {
    if (!lockRequested) return
    if (!fingerprintConfigured && fingerprintRecheckTimer.running) {
      var now = Date.now()
      if (FingerprintModel.shouldNudge(now, fingerprintLastNudgeMs, now - FingerprintModel.IDLE_CLEAR_MS, fingerprintRecheckTimer.interval)) {
        fingerprintLastNudgeMs = now
        fingerprintRecheckTimer.interval = FingerprintModel.MATCH_RETRY_MS
        fingerprintRecheckTimer.restart()
      }
      return
    }
    if (!fingerprintConfigured) return
    if (fingerprintPam.active || fingerprintAuthenticating) return
    if (!fingerprintRetryTimer.running) return
    var now = Date.now()
    if (!FingerprintModel.shouldNudge(now, fingerprintLastNudgeMs, fingerprintLastSettleMs, fingerprintRetryBackoffMs)) return
    fingerprintLastNudgeMs = now
    armFingerprintRetry(FingerprintModel.MATCH_RETRY_MS)
  }


  function armFingerprintRetry(delayMs) {
    fingerprintRetryTimer.interval = delayMs
    fingerprintRetryBackoffMs = delayMs
    fingerprintRetryDueMs = Date.now() + delayMs
    if (!fingerprintPaused) fingerprintRetryTimer.restart()
  }

  // Reset pre-sleep failures while the resume hook restarts fprintd.
  function noteFingerprintResumed() {
    var now = Date.now()
    if (FingerprintModel.inResumeGrace(now, fingerprintResumedAtMs)) return
    logEvent("fingerprint-resume: streak=" + fingerprintUnreachedStreak)
    fingerprintResumedAtMs = now
    fingerprintUnreachedStreak = 0
  }

  // A suspended PAM conversation may be orphaned by the daemon restart.
  function restartFingerprintAfterSleep() {
    noteFingerprintResumed()
    if (fingerprintAuthenticating || fingerprintPam.active) {
      if (fingerprintPam.active) fingerprintPam.abort()
      settleFingerprintAttempt()
      return
    }
    if (!fingerprintRetryTimer.running) return
    armFingerprintRetry(FingerprintModel.MATCH_RETRY_MS)
  }

  function runBlank() {
    // Nobody can read a question on a dark screen, and Enter wakes it.
    cancelLockAction()
    displayBlanked = true
    pauseFingerprint()
    if (!blankProcess.running) blankProcess.running = true
  }

  function submitPassword(value) {
    var password = String(value || "")
    if (!lockRequested || authenticatingPassword || password.length === 0) return

    runWake()
    pendingPassword = password
    answeredPrompts = []
    failureMessage = ""
    authenticatingPassword = true
    passwordAttemptPending = true

    if (!passwordPam.start()) {
      passwordAttemptPending = false
      handlePasswordFailure()
      return
    }
  }

  // Called once per PAM message, so each prompt gets one answer. A module
  // that asks the same question again within one attempt has refused the
  // answer: pam_himmelblau, for one, asks for the Hello PIN again after a
  // wrong one, until its retry limit locks the PIN. Replaying the typed secret
  // would spend every try on one typo, so the attempt fails instead
  // (omacom/omarchy#22053).
  function respondToPasswordPrompt() {
    if (!authenticatingPassword || !passwordPam.active || !passwordPam.responseRequired) return
    var prompt = String(passwordPam.message || "")
    if (answeredPrompts.indexOf(prompt) !== -1) {
      refusePasswordAttempt()
      return
    }
    answeredPrompts.push(prompt)
    passwordPam.respond(pendingPassword)
  }

  // Settles the attempt before ending the conversation, so an onError or
  // onCompleted that the abort brings finds it settled.
  function refusePasswordAttempt() {
    if (!settlePasswordAttempt()) return
    var typed = pendingPassword
    pendingPassword = ""
    passwordPam.abort()
    passwordAttemptRefused(typed)
  }

  // A child's lock screen also opens with an administrator's password; still
  // "checking" meanwhile, so nothing else starts.
  function passwordAttemptRefused(typed) {
    if (lockRequested && childAccount && typed.length > 0) {
      checkAdultPassword(typed)
      return
    }
    handlePasswordFailure()
  }

  // True for the first answer to the attempt in flight, false for a second
  // one or for one that arrives after the attempt was dropped.
  function settlePasswordAttempt() {
    if (!passwordAttemptPending) return false
    passwordAttemptPending = false
    return true
  }

  // The typed password goes even when the lock was already dismissed.
  function handlePasswordFailure() {
    authenticatingPassword = false
    pendingPassword = ""
    if (!lockRequested) return

    enteredPassword = ""
    failedAttempts += 1
    failureMessage = I18n.t("lock.authenticationFailed").arg(I18n.formatNumber(failedAttempts))
    runWake()
  }

  function startFingerprint() {
    if (!lockRequested || !sessionLock.secure || !fingerprintConfigured || fingerprintPaused) return
    if (fingerprintPam.active || fingerprintAuthenticating) return

    fingerprintAuthenticating = true
    fingerprintAttemptReachedDevice = false
    fingerprintAttemptFastError = false
    fingerprintAttemptPromptedAtMs = 0
    if (!fingerprintPam.start()) {
      // Pace a failed start while checking whether its PAM configuration was
      // removed; a definitive "no" stops retries and hides the indicator.
      settleFingerprintAttempt()
      refreshFingerprintStatus()
      return
    }
    // Bound claims that never prompt; a normal verify waits for a finger
    // under pam_fprintd's own timeout after reaching the reader.
    fingerprintReachTimer.restart()
  }

  // A prompt proves the claim landed, so stop waiting for reachability.
  function noteFingerprintReachedDevice() {
    if (fingerprintAttemptReachedDevice) return
    fingerprintAttemptReachedDevice = true
    fingerprintAttemptPromptedAtMs = Date.now()
    fingerprintReachTimer.stop()
  }

  // The reader's finger status arrives through fprintd's D-Bus property,
  // which the monitor process prints a line for. Only a finger during the
  // lock's own attempt, with the watch on, is a scan: fprintd reports one for
  // any claimant's operation, and a line already in the pipe when an unlock
  // stopped the watch would otherwise start one after unlock. A touch while
  // the displays are blanked wakes the panel and holds it lit for the match.
  function applyFingerprintMonitorLine(line) {
    var present = FingerprintModel.parseFingerPresent(line)
    if (present === null) return
    if (present && fingerprintAuthenticating && fingerprintMonitoring) {
      // The reader is shared: a finger on it may be the next user's, at the
      // login screen or in their session, so only a session on screen wakes.
      if (fingerprintPaused) runWakeIfOnScreen()
      fingerprintScanning = true
      fingerprintScanTimer.restart()
      idleBlankTimer.stop()
    } else if (!present) {
      clearFingerprintScan()
    }
  }

  // gdbus stays up while the lock can take a touch. running is not bound, so
  // the restart timer can bring it back after an exit without fighting a
  // binding.
  function syncFingerprintMonitor() {
    if (!fingerprintMonitoring) {
      fingerprintMonitorProc.quickExits = 0
      fingerprintMonitorRestartTimer.stop()
      if (fingerprintMonitorProc.running) fingerprintMonitorProc.running = false
      clearFingerprintScan()
      return
    }
    if (!fingerprintMonitorProc.running && !fingerprintMonitorRestartTimer.running) {
      fingerprintMonitorProc.startedAtMs = Date.now()
      fingerprintMonitorProc.running = true
    }
  }

  // pam_fprintd tells the lock a finger didn't take with an error message in
  // the lock's own conversation: the no-match before it retries or ends the
  // attempt, and the reader's asks to scan again. Either ends the scan, which
  // a reader that keeps reporting the finger on it would otherwise leave
  // pulsing, and shows for a moment: pam_fprintd retries at once, and a
  // finger left on the reader is matched again within milliseconds, so a
  // rejection the next scan ended was never seen. Each one counts, so a
  // rejection while the last one's red is still up shows too. The message's
  // text is translated, so it isn't read.
  // The rejection is set before the scan ends, so the display hold and the
  // pulse's reset never see a moment with neither.
  function noteFingerprintRejected() {
    logEvent("fingerprint-rejected")
    if (lockRequested && !fingerprintPaused) {
      fingerprintRejected = true
      fingerprintRejectCount += 1
      fingerprintRejectTimer.restart()
    }
    clearFingerprintScan()
  }

  function clearFingerprintScan() {
    fingerprintScanTimer.stop()
    fingerprintScanning = false
  }

  function clearFingerprintReject() {
    fingerprintRejectTimer.stop()
    fingerprintRejected = false
  }

  // abort() gives no completion signal; settle the attempt here.
  function timeoutFingerprintReach() {
    logEvent("fingerprint-reach-timeout")
    if (fingerprintPam.active) fingerprintPam.abort()
    settleFingerprintAttempt()
  }

  // onError and onCompleted can both fire; settle each attempt once.
  function settleFingerprintAttempt(deviceError) {
    if (!fingerprintAuthenticating) return
    fingerprintAuthenticating = false
    fingerprintReachTimer.stop()
    clearFingerprintScan()
    if (!lockRequested || !fingerprintConfigured) return

    // An error can arrive before the sleep watcher notices the wall-clock gap.
    var now = Date.now()
    fingerprintAttemptFastError = !!deviceError && fingerprintAttemptReachedDevice && now - fingerprintAttemptPromptedAtMs < FingerprintModel.FAST_ERROR_MS
    var usableAttempt = fingerprintAttemptReachedDevice && !fingerprintAttemptFastError
    if (!usableAttempt && fingerprintSleepWatch.running
        && FingerprintModel.spannedSleep(now - fingerprintSleepWatch.lastTickMs, fingerprintSleepWatch.interval)) {
      noteFingerprintResumed()
    }

    // Reached attempts are the steady state (one per swipe window), so only
    // the misses and the recovery from them leave a trace.
    var previousStreak = fingerprintUnreachedStreak
    var inGrace = FingerprintModel.inResumeGrace(now, fingerprintResumedAtMs)
    fingerprintUnreachedStreak = FingerprintModel.nextStreak(previousStreak, usableAttempt, inGrace)
    if (!usableAttempt) {
      var crossed = !FingerprintModel.isUnavailable(previousStreak) && FingerprintModel.isUnavailable(fingerprintUnreachedStreak)
      logEvent((crossed ? "fingerprint-unavailable" : "fingerprint-unreached") + ": streak=" + fingerprintUnreachedStreak)
    } else if (previousStreak > 0) {
      logEvent("fingerprint-recovered: streak=" + previousStreak)
    }
    fingerprintLastSettleMs = now
    armFingerprintRetry(FingerprintModel.retryDelayMs(fingerprintUnreachedStreak))
  }

  function handleFingerprintFinished(result) {
    if (result === PamResult.Success && lockRequested) {
      // A match after a run of misses is the recovery too; the unlock resets
      // the streak without settling, so log it here or it leaves no trace.
      if (fingerprintUnreachedStreak > 0) logEvent("fingerprint-recovered: streak=" + fingerprintUnreachedStreak)
      unlockIfOnScreen()
    } else {
      settleFingerprintAttempt(result === PamResult.Error)
    }
  }

  WlSessionLock {
    id: sessionLock

    locked: false

    onSecureStateChanged: {
      root.logEvent("secure=" + secure)
      if (secure) {
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
        root.startFingerprint()
      }
    }

    onLockStateChanged: {
      root.logEvent("session-locked=" + locked)

      if (locked) {
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
      }

      if (!locked && root.lockRequested) {
        root.lockRequested = false
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
        root.resetAuthenticationState()
        root.runWake()
      }
    }

    WlSessionLockSurface {
      id: lockSurface
      // Right-to-left languages read this window mirrored.
      Binding { target: lockSurface.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
      Binding { target: lockSurface.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

      color: Commons.Color.background

      LockView {
        id: lockView
        anchors.fill: parent
        readonly property var wallpaperRequest: root.lockWallpaperRequest(lockSurface.screen, width, height)
        backgroundPath: root.backgroundPath
        videoPosterPath: root.videoPosterPath
        backgroundVersion: wallpaperRequest.version
        backgroundVersionPrefix: wallpaperRequest.versionPrefix
        wallpaperDecodeSize: Qt.size(wallpaperRequest.width, wallpaperRequest.height)
        fingerprintConfigured: root.fingerprintConfigured || root.fingerprintUnavailable
        fingerprintUnavailable: root.fingerprintUnavailable
        fingerprintScanning: root.fingerprintScanning
        fingerprintRejected: root.fingerprintRejected
        fingerprintRejectCount: root.fingerprintRejectCount
        authenticatingPassword: root.authenticatingPassword
        failureMessage: root.failureMessage
        failedAttempts: root.failedAttempts
        inputEnabled: root.lockRequested
        loadBackground: root.locked
        passwordText: root.enteredPassword
        onPasswordTextEdited: function(password) { root.enteredPassword = password }
        onSubmitPassword: function(password) { root.submitPassword(password) }
        onClearFailureRequested: root.failureMessage = ""
        onWakeRequested: root.runWake()
        lockActions: root.lockActions
        pendingLockAction: root.pendingLockAction
        displayBlanked: root.displayBlanked
        onLockActionRequested: function(action) { root.requestLockAction(action) }
        onLockActionConfirmed: root.runLockAction(root.pendingLockAction)
        onLockActionCancelled: root.cancelLockAction()
      }

    }
  }

  PanelWindow {
    id: previewWindow
    // Right-to-left languages read this window mirrored.
    Binding { target: previewWindow.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
    Binding { target: previewWindow.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

    visible: root.previewVisible
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-lock-preview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    LockView {
      anchors.fill: parent
      readonly property var wallpaperRequest: root.lockWallpaperRequest(previewWindow.screen, width, height)
      backgroundPath: root.backgroundPath
      videoPosterPath: root.videoPosterPath
      backgroundVersion: wallpaperRequest.version
      backgroundVersionPrefix: wallpaperRequest.versionPrefix
      wallpaperDecodeSize: Qt.size(wallpaperRequest.width, wallpaperRequest.height)
      fingerprintConfigured: root.fingerprintConfigured || root.fingerprintUnavailable
      fingerprintUnavailable: root.fingerprintUnavailable
      fingerprintScanning: false
      fingerprintRejected: false
      authenticatingPassword: false
      failureMessage: ""
      failedAttempts: 0
      inputEnabled: false
      lockActions: root.lockActions
      loadBackground: root.previewVisible
      passwordText: ""
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.previewVisible = false
    }
  }

  PamContext {
    id: passwordPam
    config: "omarchy-lock-password"
    user: root.userName

    // Not onResponseRequiredChanged as well: it fires for the same prompt,
    // and a second answer would be read as the answer to the next prompt.
    onPamMessage: root.respondToPasswordPrompt()

    onCompleted: function(result) {
      if (!root.settlePasswordAttempt()) return
      var typed = root.pendingPassword
      root.pendingPassword = ""

      if (root.lockRequested && result === PamResult.Success) {
        root.unlockIfOnScreen()
        return
      }
      root.passwordAttemptRefused(typed)
    }

    onError: function(error) {
      if (!root.settlePasswordAttempt()) return
      root.handlePasswordFailure()
    }
  }

  PamContext {
    id: fingerprintPam
    config: "omarchy-lock-fingerprint"
    user: root.userName

    onPamMessage: {
      if (messageIsError) root.noteFingerprintRejected()
      else root.noteFingerprintReachedDevice()
    }

    onCompleted: function(result) {
      root.handleFingerprintFinished(result)
    }

    onError: function(error) {
      root.settleFingerprintAttempt(true)
    }
  }

  // The desktop background service already decodes and caches still wallpapers
  // per output at physical screen size. Sharing that cache entry per output
  // avoids decoding the wallpaper twice at startup and on theme changes, and
  // avoids holding a second copy in RAM. Video posters, in-place overwrites,
  // outputs without a desktop panel, and sessions without the background
  // service keep the hidden preload so suspend-after-lock still draws frame 1.
  readonly property var backgroundService: {
    var _ = root.shell ? root.shell.services : null
    return root.shell ? root.shell.serviceFor("omarchy.background") : null
  }
  readonly property string lockWallpaperPath: videoBackground ? videoPosterPath : backgroundPath
  readonly property string lockWallpaperUrl: lockWallpaperPath && !Util.isVideoPath(lockWallpaperPath)
    ? Util.fileUrl(lockWallpaperPath) + "?lockv=" + backgroundVersion
    : ""

  Connections {
    target: root.backgroundService
    function onDisplayedBackgroundChanged() {
      root.refreshBackground()
    }
  }

  function desktopStillEntry(screen) {
    if (!screen || videoBackground || !backgroundPath) return null
    if (!backgroundService || typeof backgroundService.stillCacheEntry !== "function") return null
    return backgroundService.stillCacheEntry(screen, backgroundPath, backgroundSignature)
  }

  function desktopStillPending(screen) {
    if (!screen || lockRequested || videoBackground || !backgroundPath) return false
    if (!backgroundService || typeof backgroundService.stillPending !== "function") return false
    if (readlinkProc.running) return true
    return backgroundService.stillPending(screen, backgroundPath, backgroundSignature)
  }

  function lockWallpaperRequest(screen, fallbackWidth, fallbackHeight) {
    var entry = desktopStillEntry(screen)
    if (entry) {
      return {
        version: entry.version,
        versionPrefix: "v",
        width: entry.width,
        height: entry.height,
        shared: true
      }
    }
    return {
      version: backgroundVersion,
      versionPrefix: "lockv",
      width: fallbackWidth,
      height: fallbackHeight,
      shared: false
    }
  }

  Variants {
    model: Quickshell.screens

    Image {
      required property var modelData
      // Skip the hidden preload on outputs where the desktop background panel
      // already owns this still (or is probing its native dimensions at startup).
      readonly property bool desktopOwnsOutput: root.desktopStillEntry(modelData) !== null || root.desktopStillPending(modelData)
      visible: false
      source: desktopOwnsOutput ? "" : root.lockWallpaperUrl
      sourceSize.width: modelData.width
      sourceSize.height: modelData.height
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: true
    }
  }

  Timer {
    id: fingerprintRetryTimer
    interval: FingerprintModel.MATCH_RETRY_MS
    repeat: false
    onTriggered: root.startFingerprint()
  }

  // Detect resume both during an active attempt and during backoff.
  Timer {
    id: fingerprintSleepWatch
    interval: 1000
    repeat: true
    running: root.lockRequested && root.fingerprintConfigured && (!root.fingerprintPaused || root.fingerprintAuthenticating)
    property double lastTickMs: 0
    onRunningChanged: lastTickMs = Date.now()
    onTriggered: {
      var now = Date.now()
      var slept = FingerprintModel.spannedSleep(now - lastTickMs, interval)
      lastTickMs = now
      if (slept) root.restartFingerprintAfterSleep()
    }
  }

  // Timers stand still through a suspend, so the first tick after a resume
  // sees the wall clock jump. Runs only for the seconds after a lock request
  // that a suspend can take to begin.
  Timer {
    id: fingerprintResumeTimer
    interval: 1000
    repeat: true
    property int ticksLeft: 0
    property double lastTickMs: 0
    onTriggered: {
      var now = Date.now()
      var slept = FingerprintModel.spannedSleep(now - lastTickMs, interval)
      lastTickMs = now
      if (slept && root.lockRequested && root.fingerprintPaused) {
        stop()
        root.fingerprintSleptWhilePaused = true
        // A panel blanked before the sleep stays dark through the resume, and
        // opening the lid is no input that would light it (Omarchy eb7cfd015).
        root.wakeIfOnScreen()
        root.resumeFingerprintIfOnScreen()
        root.armBlankTimer(idleBlankTimer.lightUpMs)
      } else if (slept || !root.fingerprintPaused || --ticksLeft <= 0) {
        stop()
      }
    }
  }

  Timer {
    id: fingerprintReachTimer
    interval: FingerprintModel.REACH_TIMEOUT_MS
    repeat: false
    onTriggered: root.timeoutFingerprintReach()
  }

  Process {
    id: readlinkProc
    command: ["bash", "-c", "path=$(readlink -f -- \"$1\") && printf '%s\\n%s\\n' \"$path\" \"$(stat -Lc '%y:%s:%i' -- \"$path\" 2>/dev/null)\"", "_", root.currentBackgroundLink]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var next = String(lines[0] || "").trim()
        var signature = String(lines[1] || "").trim()
        if (next !== root.backgroundPath) {
          root.videoPosterPath = ""
          root.backgroundPath = next
          root.backgroundSignature = signature
          root.backgroundVersion += 1
        } else if (signature !== root.backgroundSignature) {
          root.backgroundSignature = signature
          root.backgroundVersion += 1
        }
        root.refreshPoster()
      }
    }
  }

  Process {
    id: posterProc
    property string sourcePath: ""
    command: ["bash", Quickshell.env("OMARCHY_PATH") + "/shell/plugins/lock/poster.sh", sourcePath]
    stdout: StdioCollector { id: posterOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (sourcePath !== root.backgroundPath) {
        root.refreshPoster()
      } else {
        root.videoPosterPath = exitCode === 0 ? String(posterOutput.text || "").trim() : ""
      }
    }
  }

  // Keep fprintd errors distinguishable from an explicit empty enrollment.
  Process {
    id: fingerprintCheckProc
    command: ["bash", "-c", "if [[ -f /etc/pam.d/omarchy-lock-fingerprint ]] && command -v fprintd-list >/dev/null 2>&1; then LC_ALL=C fprintd-list \"$USER\" 2>&1; else echo no; fi"]
    stdout: StdioCollector { id: fingerprintCheckStdout; waitForEnd: true }
    onExited: root.applyFingerprintProbe(fingerprintCheckStdout.text)
  }

  // Retries a probe that could not reach fprintd, paced like the attempt
  // retries so a daemon that stays unreachable is asked about ever less often.
  Timer {
    id: fingerprintRecheckTimer
    interval: FingerprintModel.ERROR_RETRY_BASE_MS
    repeat: false
    onTriggered: root.refreshFingerprintStatus()
  }

  Process {
    id: strandedLockCheckProc
    // $PPID is this shell: a crash re-execs in place, so its pid is the one to skip.
    command: ["bash", "-c", "omarchy-hyprland-session-lock-stranded \"$PPID\""]
    onExited: function(exitCode) {
      // No output to read the lock off yet.
      if (exitCode === 2) return

      root.strandedLockResolved = true

      // A lock taken while this was in flight is this shell's own.
      root.strandedLock = exitCode === 0 && !root.currentlyLocked()
      root.recoverStrandedLock()
    }
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: lockActionsProc
    command: ["omarchy-mu-lock-action", "capabilities"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.lockActions = LockActions.available(LockActions.parseCapabilities(text))
    }
  }

  // A child's account (omarchy-child): their lock screen also takes an
  // administrator's password, so a parent can get into a child's locked session.
  // The helper answers through the child's NOPASSWD grant, rate limited and logged,
  // after the child's own password was refused; the password goes over stdin, never
  // argv, and both run by absolute path, so nothing on the child's PATH sees it. A
  // child who can change their own session could still read it (README).
  property bool childAccount: false

  Process {
    command: ["id", "-nG"]
    running: true
    stdout: StdioCollector {
      onStreamFinished: root.childAccount = (" " + String(text || "").trim() + " ").indexOf(" omarchy-child ") !== -1
    }
  }

  function checkAdultPassword(password) {
    adultCheck.secret = password
    adultCheck.running = true
  }

  Process {
    id: adultCheck
    property string secret: ""
    command: ["/usr/bin/sudo", "-n", "/usr/bin/omarchy-mu-user-helper", "adult-check"]
    stdinEnabled: true
    onStarted: {
      write(secret + "\n")
      secret = ""
    }
    onExited: function(exitCode) {
      if (root.lockRequested && exitCode === 0) {
        root.logEvent("adult-unlock")
        root.unlockIfOnScreen()
        return
      }
      root.authenticatingPassword = false
      if (!root.lockRequested) return
      root.handlePasswordFailure()
    }
  }

  Process {
    id: lockActionProc
    onExited: function(exitCode) {
      if (exitCode === 0) return
      if (command[1] === "switchUser") root.awaitingGreeterUnlock = false
      if (!root.lockRequested) return
      root.logEvent("lock-action-failed: " + command[1] + " exit=" + exitCode)
      root.failureMessage = strings.t("failed")
      root.runWake()
    }
  }

  Process {
    id: greeterUnlockWatch
    command: ["omarchy-mu-lock-action", "watch-unlock"]
    running: root.awaitingGreeterUnlock
    stdout: SplitParser {
      onRead: function(line) {
        if (!root.awaitingGreeterUnlock || !LockActions.isUnlockSignal(line)) return
        greeterUnlockActive.running = true
      }
    }
  }

  // The login screen asks for the unlock a moment before it switches back here. A lock that
  // ended before that would stay on the screen: the compositor can't draw without
  // the displays, and nothing asks it to redraw once it has them. If the session
  // doesn't come back, that password was for a moment that has passed: it stays
  // locked, and the lock's own password opens it.
  Process {
    id: greeterUnlockActive
    command: ["omarchy-mu-lock-action", "wait-active"]
    onExited: function(exitCode) {
      if (!root.awaitingGreeterUnlock) return
      if (exitCode !== 0) {
        root.logEvent("login-screen-unlock-expired")
        return
      }
      root.logEvent("unlocked-from-login-screen")
      root.finishUnlock()
    }
  }

  // bash: a command that can't be found has to end in an exit status.
  Process {
    id: unlockOnScreenCheck
    command: ["bash", "-c", "omarchy-mu-lock-action session-active"]
    onExited: function(exitCode) {
      if (!root.unlockConfirming) return
      root.unlockConfirming = false
      if (!root.lockRequested) return
      if (!LockActions.isBackgroundAnswer(exitCode)) {
        root.finishUnlock()
        return
      }
      root.logEvent("unlock-refused: session in the background")
      root.authenticatingPassword = false
      root.enteredPassword = ""
      root.releaseFingerprint()
    }
  }

  Process {
    id: fingerprintOnScreenCheck
    command: ["bash", "-c", "omarchy-mu-lock-action session-active"]
    onExited: function(exitCode) {
      if (!LockActions.isBackgroundAnswer(exitCode)) root.resumeFingerprint()
    }
  }

  Process {
    id: resumeWakeCheck
    command: ["bash", "-c", "omarchy-mu-lock-action session-active"]
    onExited: function(exitCode) {
      if (LockActions.isBackgroundAnswer(exitCode)) return
      root.displayBlanked = false
      if (!wakeProcess.running) wakeProcess.running = true
    }
  }

  Process {
    id: lidWakeCheck
    command: ["bash", "-c", "omarchy-mu-lock-action session-active"]
    onExited: function(exitCode) {
      if (!LockActions.isBackgroundAnswer(exitCode)) root.runWake()
    }
  }

  // A question nobody answered doesn't wait for the next Enter.
  Timer {
    id: lockActionTimeout
    interval: 10000
    repeat: false
    onTriggered: root.cancelLockAction()
  }

  Process {
    id: wakeProcess
    command: ["bash", "-c", "omarchy-system-wake"]
  }

  Process {
    id: blankProcess
    // The displays belong to whoever is using the machine: from the background
    // of a switched user, this would turn theirs off.
    command: ["bash", "-c", "omarchy-mu-lock-action session-active || exit 0; omarchy-brightness-keyboard off; omarchy-brightness-display off"]
  }

  Timer {
    id: idleBlankTimer
    readonly property int idleMs: 5000
    // For a panel that is still lighting up: after a resume, which reaches
    // this as soon as the kernel thaws (on NVIDIA it waits out a VT switch and
    // a modeset), after a wake of a panel the lock turned off, on a display
    // that just arrived, and for the lock that comes up with the session. The
    // idle run-up blanked the lock just as it appeared.
    readonly property int lightUpMs: 15000
    // How long after the shell starts a lock still counts as the session's own.
    readonly property int startupWindowMs: 30000
    interval: idleMs
    repeat: false
    property double armedAt: 0
    onTriggered: {
      // A countdown frozen by suspend fires right after resume, which would
      // blank the freshly woken unlock screen under the user. Wall-clock time
      // exposes the gap: take a fresh run-up instead of blanking.
      if (Date.now() - armedAt > interval + 2000) {
        root.armBlankTimer(lightUpMs)
        return
      }
      // Only a password check in flight should hold the display up. The
      // fingerprint PAM stays armed for the whole lock, so gating on
      // `authenticating` here would keep the panel lit until unlock.
      // Nor should a question go dark before its own timeout.
      if (root.pendingLockAction !== null) {
        root.armBlankTimer()
        return
      }
      if (root.lockRequested && !root.authenticatingPassword && !root.fingerprintHoldsDisplay) root.runBlank()
    }
  }

  // Hyprland lights the panel for any key, but a bound key like volume never
  // reaches the lock surface, so nothing re-arms the blank and the lock stays
  // lit. Blank once input has been quiet for the run-up and no countdown is
  // pending, so the resume run-up is left alone.
  IdleMonitor {
    id: lockIdleMonitor
    enabled: root.lockRequested
    timeout: idleBlankTimer.idleMs / 1000
    respectInhibitors: false
    onIsIdleChanged: {
      if (isIdle && root.lockRequested && !root.authenticatingPassword && !root.fingerprintHoldsDisplay && !idleBlankTimer.running) root.runBlank()
    }
  }

  // The verdict or the finger leaving ends a scan; this bounds one that
  // neither ended, so the icon can't pulse until the attempt times out.
  Timer {
    id: fingerprintScanTimer
    objectName: "fingerprintScanTimer"
    interval: FingerprintModel.SCAN_TIMEOUT_MS
    repeat: false
    onTriggered: {
      root.logEvent("fingerprint-scan-timeout")
      root.clearFingerprintScan()
    }
  }

  // A rejected finger shows for a moment, then the icon waits again.
  Timer {
    id: fingerprintRejectTimer
    objectName: "fingerprintRejectTimer"
    interval: FingerprintModel.REJECT_SHOW_MS
    repeat: false
    onTriggered: root.clearFingerprintReject()
  }

  // Quickshell has no D-Bus client of its own, so gdbus (GLib's, which
  // Quickshell depends on) watches fprintd's device for the shell, and its
  // lines are read as they come: gdbus flushes each one. It keeps watching
  // through fprintd's idle exits and restarts, and restarts with backoff if
  // gdbus itself exits (e.g. a bus restart).
  Process {
    id: fingerprintMonitorProc
    objectName: "fingerprintMonitor"
    property double startedAtMs: 0
    property int quickExits: 0
    command: ["gdbus", "monitor", "--system", "--dest", "net.reactivated.Fprint"]
    stdout: SplitParser {
      onRead: function(line) { root.applyFingerprintMonitorLine(line) }
    }
    onRunningChanged: {
      if (running) startedAtMs = Date.now()
    }
    onExited: function(exitCode) {
      root.clearFingerprintScan()
      if (!root.fingerprintMonitoring) return
      root.logEvent("fingerprint-monitor-exited: code=" + exitCode)
      var elapsed = Date.now() - startedAtMs
      quickExits = elapsed >= 0 && elapsed < FingerprintModel.MONITOR_QUICK_EXIT_MS ? quickExits + 1 : 0
      fingerprintMonitorRestartTimer.interval = FingerprintModel.monitorRestartDelayMs(quickExits)
      fingerprintMonitorRestartTimer.restart()
    }
  }

  // A bus restart can make gdbus exit at once. Back off so that cannot
  // spin for the whole lock; the first misses wait a second.
  Timer {
    id: fingerprintMonitorRestartTimer
    objectName: "fingerprintMonitorRestartTimer"
    interval: FingerprintModel.MONITOR_RESTART_BASE_MS
    repeat: false
    onTriggered: {
      if (root.fingerprintMonitoring && !fingerprintMonitorProc.running) {
        fingerprintMonitorProc.running = true
      }
    }
  }

  Timer {
    id: sessionLockStabilizeTimer
    interval: 500
    repeat: false
    onTriggered: root.requestSessionLock()
  }

  Timer {
    id: pendingSessionLockTimer
    interval: 100
    repeat: true
    onTriggered: root.requestSessionLock()
  }

  Timer {
    id: strandedLockRetryTimer
    interval: 500
    repeat: true
    // Covers the compositor settling; screens coming back re-arm it.
    readonly property int budget: 20
    property int remaining: 20
    running: !root.strandedLockResolved && remaining > 0

    function rearm() {
      if (!root.strandedLockResolved) remaining = budget
    }

    onTriggered: {
      remaining -= 1
      root.checkStrandedLock()
    }
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      var screens = root.realScreenCount()
      if (screens > root.knownScreenCount) {
        root.resumeFingerprintIfOnScreen()
        if (root.lockRequested) root.armBlankTimer(idleBlankTimer.lightUpMs)
      }
      root.knownScreenCount = screens
      root.requestSessionLock()

      // A monitor still coming up has no workspace, so cannot answer yet.
      strandedLockRetryTimer.rearm()
      root.checkStrandedLock()
    }
  }

  onAuthenticatingPasswordChanged: {
    if (!lockRequested) return
    if (authenticatingPassword) idleBlankTimer.stop()
    else armBlankTimer()
  }

  onFingerprintMonitoringChanged: syncFingerprintMonitor()

  // The hold ends with a fresh run-up, unless the lock is gone, the displays
  // are already off, or a password check holds them in its own right. The
  // run-up is the idle one even inside a resume's longer grace: a finger on
  // the reader means the panel is lit and someone is at it.
  onFingerprintHoldsDisplayChanged: {
    if (!lockRequested) return
    if (fingerprintHoldsDisplay) idleBlankTimer.stop()
    else if (!fingerprintPaused && !authenticatingPassword) armBlankTimer()
  }

  FileView {
    path: "/etc/pam.d/omarchy-lock-password"
    watchChanges: true
    printErrors: false
    onLoaded: root.passwordPamConfigured = true
    onLoadFailed: root.passwordPamConfigured = false
    onFileChanged: reload()
  }

  // No lock before PAM is known good. An answer from before then may be stale --
  // the failsafe can be cleared from a TTY -- so re-ask rather than act on it.
  onPasswordPamConfiguredChanged: {
    if (!passwordPamConfigured) return

    strandedLock = false
    strandedLockResolved = false
    strandedLockRetryTimer.rearm()
    checkStrandedLock()
  }

  Component.onCompleted: {
    knownScreenCount = realScreenCount()
    refreshLockActions()
    refreshBackground()
    refreshFingerprintStatus()
    checkStrandedLock()
  }

  ShellIpc {
    target: "lock"

    function lock(): string {
      if (!root.passwordPamConfigured) return "missing-pam"
      // omarchy-system-sleep-lock asks for the lock before every suspend.
      if (root.currentlyLocked()) root.noteSleepRequested()
      if (!root.currentlyLocked() && !root.beginLock()) return "failed"
      return "ok"
    }

    // For omarchy-mu-user-switch (System > Switch User).
    function switchUser(): string {
      if (!root.lockRequested || !sessionLock.secure) return "not-locked"
      root.runLockAction({ id: "switchUser" })
      return "ok"
    }

    function releaseReader(): string {
      root.releaseFingerprint()
      return "ok"
    }

    function isLocked(): string {
      return root.currentlyLocked() ? "true" : "false"
    }

    function wake(): string {
      if (!root.currentlyLocked()) return "unlocked"
      // "ok" behind the login screen too: the caller's fallback would light
      // the displays of whoever is on screen.
      root.runWakeIfOnScreen()
      return "ok"
    }

    function status(): string {
      return JSON.stringify({
        locked: root.currentlyLocked(),
        requested: root.lockRequested,
        pending: root.pendingSessionLock,
        sessionLocked: sessionLock.locked,
        secure: sessionLock.secure,
        realScreens: root.realScreenCount(),
        passwordPam: root.passwordPamConfigured,
        fingerprint: root.fingerprintConfigured,
        fingerprintUnavailable: root.fingerprintUnavailable,
        authenticating: root.authenticating,
        lastEvent: root.lastEvent,
        lastEventAt: root.lastEventAt
      })
    }

    function preview(): string {
      root.refreshBackground()
      root.refreshFingerprintStatus()
      root.previewVisible = true
      return "ok"
    }

    function hidePreview(): string {
      root.previewVisible = false
      return "ok"
    }
  }
}
