import Quickshell
import QtQuick
import "../hyprconf"

// Monitor pill for the top bar. Click → panel to arrange the outputs (which
// side each one sits on), turn them on/off and pick resolution + refresh
// rate. All state and the hyprctl plumbing live in the Displays singleton.
Pill {
  id: root

  property bool panelOpen: false
  pillOpen: panelOpen

  implicitWidth: icoText.implicitWidth + 14

  Text {
    id: icoText
    anchors.centerIn: parent
    text: ""            // Font Awesome desktop
    font.family: Theme.font
    font.pixelSize: 13
    color: Displays.pending ? Theme.live
         : root.panelOpen ? Theme.accent : Theme.text
    Behavior on color { ColorAnimation { duration: 200 } }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.panelOpen = !root.panelOpen
  }

  onPanelOpenChanged: if (panelOpen) Displays.refresh()

  // click-outside close, pinned to this bar's monitor
  Catcher {
    screen: root.QsWindow.window ? root.QsWindow.window.screen : null
    active: root.panelOpen
    onClicked: root.panelOpen = false
  }

  Tip {
    target: root
    shown: root.panelOpen
    showDelay: 0
    content: panelView
  }

  // small selectable chip (resolutions, refresh rates, sides)
  component Chip: Rectangle {
    id: chip
    property string label: ""
    property bool on: false
    property bool enabledChip: true
    signal clicked

    implicitWidth: chipText.implicitWidth + 14
    implicitHeight: 22
    radius: 5
    opacity: enabledChip ? 1 : 0.4
    color: chip.on ? Theme.accent
         : chipMa.containsMouse ? Theme.hover : Theme.surface
    border.color: chip.on ? Theme.accent : Theme.border
    Behavior on color { ColorAnimation { duration: 150 } }
    scale: chipMa.pressed ? 0.95 : 1
    Behavior on scale { NumberAnimation { duration: 110 } }

    Text {
      id: chipText
      anchors.centerIn: parent
      text: chip.label
      font.family: Theme.font
      font.pixelSize: 11
      font.bold: chip.on
      color: chip.on ? Theme.deep : Theme.text
    }

    MouseArea {
      id: chipMa
      anchors.fill: parent
      enabled: chip.enabledChip && !Displays.busy
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: chip.clicked()
    }
  }

  component SecLabel: Text {
    font.family: Theme.font
    font.pixelSize: 10
    font.bold: true
    color: Theme.muted
  }

  Component {
    id: panelView

    Column {
      id: panel
      width: 440
      spacing: 10

      // ----- header ----------------------------------------------------
      Item {
        width: parent.width
        height: 22

        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: "  Monitores"
          font.family: Theme.font
          font.pixelSize: 13
          font.bold: true
          color: Theme.text
        }

        Text {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: Displays.busy ? "aplicando…" : ""
          font.family: Theme.font
          font.pixelSize: 12
          color: refreshMa.containsMouse ? Theme.accent : Theme.muted
          MouseArea {
            id: refreshMa
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Displays.refresh()
          }
        }
      }

      // ----- probation banner (mode change) -----------------------------
      Rectangle {
        visible: Displays.pending
        width: parent.width
        height: 38
        radius: 6
        color: Theme.surface
        border.color: Theme.live

        Text {
          anchors.left: parent.left
          anchors.leftMargin: 10
          anchors.verticalCenter: parent.verticalCenter
          text: "Manter esta configuração?  Revertendo em " + Displays.secondsLeft + "s"
          font.family: Theme.font
          font.pixelSize: 11
          color: Theme.text
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: 6
          anchors.verticalCenter: parent.verticalCenter
          spacing: 5
          TextButton { label: "Reverter"; onClicked: Displays.revert() }
          TextButton { label: "Manter"; accent: true; onClicked: Displays.keep() }
        }
      }

      // ----- layout preview --------------------------------------------
      Rectangle {
        id: preview
        width: parent.width
        height: 120
        radius: 6
        color: Theme.deep
        border.color: Theme.border

        readonly property var enabledMons: Displays.monitors.filter(m => !m.disabled)
        readonly property var box: {
          let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
          for (const m of enabledMons) {
            const s = Displays.logical(m, m.width, m.height);
            x0 = Math.min(x0, m.x); y0 = Math.min(y0, m.y);
            x1 = Math.max(x1, m.x + s.w); y1 = Math.max(y1, m.y + s.h);
          }
          if (!enabledMons.length) return { x: 0, y: 0, w: 1, h: 1 };
          return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
        }
        readonly property real k: Math.min((width - 24) / box.w, (height - 20) / box.h)

        Repeater {
          model: preview.enabledMons

          Rectangle {
            required property var modelData
            readonly property var s: Displays.logical(modelData, modelData.width, modelData.height)
            x: (preview.width - preview.box.w * preview.k) / 2 + (modelData.x - preview.box.x) * preview.k
            y: (preview.height - preview.box.h * preview.k) / 2 + (modelData.y - preview.box.y) * preview.k
            width: s.w * preview.k - 2
            height: s.h * preview.k - 2
            radius: 4
            color: Theme.surface
            border.color: Theme.accent2

            Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            Column {
              anchors.centerIn: parent
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData.name
                font.family: Theme.font
                font.pixelSize: 11
                font.bold: true
                color: Theme.text
              }
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData.width + "×" + modelData.height + " · "
                    + Displays.hzLabel(modelData.refresh) + "Hz"
                font.family: Theme.font
                font.pixelSize: 9
                color: Theme.muted
              }
            }
          }
        }
      }

      // ----- one card per output ---------------------------------------
      Repeater {
        model: Displays.monitors

        Rectangle {
          id: card
          required property var modelData
          readonly property var mon: modelData
          readonly property var cur: Displays.currentMode(mon)
          readonly property var others:
              Displays.monitors.filter(o => o.name !== mon.name && !o.disabled)
          property string anchorName: others.length ? others[0].name : ""
          readonly property string side: Displays.sideOf(mon.name, anchorName)

          width: panel.width
          height: cardCol.implicitHeight + 16
          radius: 6
          color: Theme.surface
          border.color: Theme.border
          opacity: mon.disabled ? 0.75 : 1

          Column {
            id: cardCol
            anchors.fill: parent
            anchors.margins: 8
            spacing: 7

            // title + on/off
            Item {
              width: parent.width
              height: 24

              Column {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                Text {
                  text: card.mon.name + (card.mon.mirror ? "  (espelhando " + card.mon.mirror + ")" : "")
                  font.family: Theme.font
                  font.pixelSize: 12
                  font.bold: true
                  color: Theme.text
                }
                Text {
                  text: card.mon.description
                  width: 300
                  elide: Text.ElideRight
                  font.family: Theme.font
                  font.pixelSize: 9
                  color: Theme.muted
                }
              }

              TextButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                label: card.mon.disabled ? "  Desligado" : "  Ligado"
                accent: !card.mon.disabled
                tooltip: card.mon.disabled ? "Ativar este monitor" : "Desativar este monitor"
                onClicked: Displays.setEnabled(card.mon.name, card.mon.disabled)
              }
            }

            // side (relative to another active output)
            Column {
              visible: !card.mon.disabled && card.others.length > 0
              width: parent.width
              spacing: 4

              SecLabel { text: "LADO  (em relação a " + card.anchorName + ")" }

              // pick the reference monitor when there are 3+
              Flow {
                visible: card.others.length > 1
                width: parent.width
                spacing: 4
                Repeater {
                  model: card.others
                  Chip {
                    required property var modelData
                    label: modelData.name
                    on: card.anchorName === modelData.name
                    onClicked: card.anchorName = modelData.name
                  }
                }
              }

              Row {
                spacing: 4
                Repeater {
                  model: [
                    { k: "left",  t: "  Esquerda" },
                    { k: "above", t: "  Acima" },
                    { k: "below", t: "  Abaixo" },
                    { k: "right", t: "Direita  " }
                  ]
                  Chip {
                    required property var modelData
                    label: modelData.t
                    on: card.side === modelData.k
                    onClicked: Displays.place(card.mon.name, card.anchorName, modelData.k)
                  }
                }
              }
            }

            // resolution
            Column {
              visible: !card.mon.disabled
              width: parent.width
              spacing: 4

              SecLabel { text: "RESOLUÇÃO" }

              Flow {
                width: parent.width
                spacing: 4
                Repeater {
                  model: card.mon.disabled ? [] : Displays.resolutions(card.mon)
                  Chip {
                    required property var modelData
                    label: modelData.label
                    on: card.mon.width === modelData.w && card.mon.height === modelData.h
                    onClicked: {
                      // keep the current refresh rate if this resolution has it
                      const rs = Displays.rates(card.mon, modelData.w, modelData.h);
                      if (!rs.length) return;
                      let pick = rs[0];
                      for (const r of rs)
                        if (card.cur && Math.abs(r.hz - card.cur.hz) < 0.5) { pick = r; break; }
                      Displays.setMode(card.mon.name, pick.str);
                    }
                  }
                }
              }
            }

            // refresh rate
            Column {
              visible: !card.mon.disabled
              width: parent.width
              spacing: 4

              SecLabel { text: "TAXA DE ATUALIZAÇÃO" }

              Flow {
                width: parent.width
                spacing: 4
                Repeater {
                  model: card.mon.disabled ? []
                       : Displays.rates(card.mon, card.mon.width, card.mon.height)
                  Chip {
                    required property var modelData
                    label: Displays.hzLabel(modelData.hz) + " Hz"
                    on: card.cur !== null && card.cur.str === modelData.str
                    onClicked: Displays.setMode(card.mon.name, modelData.str)
                  }
                }
              }
            }
          }
        }
      }

      // ----- errors ----------------------------------------------------
      Text {
        visible: Displays.error !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: "  " + Displays.error
        font.family: Theme.font
        font.pixelSize: 11
        color: Theme.err
      }

      Text {
        width: parent.width
        wrapMode: Text.Wrap
        text: "Resolução e Hz voltam sozinhos em " + Displays.confirmSecs
            + "s se não confirmar. O resto é salvo direto no hyprland.lua."
        font.family: Theme.font
        font.pixelSize: 9
        color: Theme.idleText
      }
    }
  }
}
