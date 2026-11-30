import QtQuick
// Stand-in for Omarchy's default/splash/ui/Password.qml: what greeter.qml uses.
QtObject {
  property bool editable: false
  property string text: ""
  property bool failed: false
  property bool revealed: false
  function append(typed) { if (editable) { text += typed; failed = false } }
  function clear() { if (editable) text = "" }
  function take() { const taken = text; text = ""; failed = false; return taken }
}
