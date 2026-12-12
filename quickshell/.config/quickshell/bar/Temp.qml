import Quickshell
import Quickshell.Io
import QtQuick
import "../hyprconf"

// CPU package temperature (x86_pkg_temp thermal zone, falling back to the
// first zone). Polled every 3 s; turns warm/red when the CPU runs hot.
Pill {
  id: root

  property int celsius: -1
  readonly property bool hot: celsius >= 85
  readonly property bool warm: celsius >= 70

  visible: celsius >= 0
  implicitWidth: label.implicitWidth + 16

  Text {
    id: label
    anchors.centerIn: parent
    font.family: Theme.font
    font.bold: true
    font.pixelSize: 12
    text: " " + root.celsius + "°C"
    color: root.hot ? Theme.err : (root.warm ? Theme.accent2 : Theme.accent)
    Behavior on color { ColorAnimation { duration: 200 } }
  }

  Process {
    id: proc
    command: ["sh", "-c",
      "for z in /sys/class/thermal/thermal_zone*; do "
      + "[ \"$(cat $z/type)\" = x86_pkg_temp ] && { cat $z/temp; exit; }; done; "
      + "cat /sys/class/thermal/thermal_zone0/temp"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const v = parseInt(text.trim());
        if (!isNaN(v)) root.celsius = Math.round(v / 1000);
      }
    }
  }

  Timer {
    interval: 3000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!proc.running) proc.running = true
  }

  MouseArea {
    id: hover
    anchors.fill: parent
    hoverEnabled: true
  }

  Tip {
    target: root
    shown: hover.containsMouse && root.celsius >= 0
    text: "CPU " + root.celsius + "°C"
  }
}
