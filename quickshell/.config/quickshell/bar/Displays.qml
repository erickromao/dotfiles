pragma Singleton
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import "../hyprconf"

// Monitor layout state + actions for the bar's monitor panel (Monitors.qml).
//
// Reads `hyprctl monitors all -j`, edits a copy of the layout and hands the
// whole thing to monitors.py, which turns it into hl.monitor() rules, applies
// them with `hyprctl eval` and (persist) rewrites the marked monitor block
// (`-- >>> monitors` … `-- <<< monitors`) in hyprland.lua.
//
// Resolution / refresh changes are applied on probation: they are NOT saved
// and revert by themselves after `confirmSecs` unless kept (a mode the panel
// cannot be seen on would otherwise leave a black screen). The countdown
// lives here, not in the panel, so it survives the panel closing, and the
// Keep / Revert prompt is its own overlay window centred on the output that
// changed (a prompt inside the panel was easy to miss: clicking outside
// closed the panel and the change silently reverted).
Singleton {
  id: root

  // [{ name, description, disabled, width, height, refresh, x, y, scale,
  //    transform, mirror, modes: [{ w, h, hz, str }] }]
  property var monitors: []
  property bool busy: false
  property string error: ""

  // probation state for a mode change
  readonly property int confirmSecs: 20
  property bool pending: false
  property int secondsLeft: 0
  property var previous: null      // rules to go back to
  property string pendingOutput: "" // output whose mode is on probation

  readonly property string script:
      Quickshell.shellDir + "/bar/monitors.py"

  // ----- reading ---------------------------------------------------------
  function refresh() { if (!reader.running) reader.running = true; }

  Process {
    id: reader
    command: ["hyprctl", "monitors", "all", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.monitors = root.parse(JSON.parse(text)); }
        catch (e) { root.error = "hyprctl: " + e; }
      }
    }
  }

  function parse(list) {
    const out = list.map(m => {
      const seen = {};
      const modes = [];
      for (const s of (m.availableModes || [])) {
        const r = /^(\d+)x(\d+)@([\d.]+)Hz$/.exec(s);
        if (!r) continue;
        const key = r[1] + "x" + r[2] + "@" + r[3];
        if (seen[key]) continue;
        seen[key] = true;
        modes.push({ w: +r[1], h: +r[2], hz: +r[3], str: key });
      }
      return {
        id: m.id,
        name: m.name,
        description: (m.make && m.model) ? (m.make.replace(/,.*$/, "") + " " + m.model)
                                         : (m.description || ""),
        disabled: !!m.disabled,
        width: m.width, height: m.height, refresh: m.refreshRate,
        x: m.x, y: m.y,
        scale: m.scale || 1,
        transform: m.transform || 0,
        mirror: (m.mirrorOf && m.mirrorOf !== "none") ? m.mirrorOf : "",
        modes: modes
      };
    });
    out.sort((a, b) => a.id - b.id);
    return out;
  }

  // ----- helpers for the panel -------------------------------------------
  function find(name) {
    for (const m of root.monitors) if (m.name === name) return m;
    return null;
  }

  function enabledCount() {
    return root.monitors.filter(m => !m.disabled).length;
  }

  // unique resolutions, biggest first
  function resolutions(m) {
    const seen = {};
    const out = [];
    for (const md of m.modes) {
      const k = md.w + "x" + md.h;
      if (!seen[k]) { seen[k] = true; out.push({ w: md.w, h: md.h, label: k }); }
    }
    out.sort((a, b) => (b.w * b.h) - (a.w * a.h) || b.w - a.w);
    return out;
  }

  // refresh rates offered for one resolution, fastest first
  function rates(m, w, h) {
    return m.modes.filter(md => md.w === w && md.h === h)
                  .sort((a, b) => b.hz - a.hz);
  }

  function hzLabel(hz) {
    const r = Math.round(hz);
    return Math.abs(hz - r) < 0.02 ? String(r) : hz.toFixed(2);
  }

  // the available mode closest to the current one (current refreshRate is
  // reported as e.g. 60.004, the mode list says 60.00)
  function currentMode(m) {
    let best = null;
    for (const md of m.modes) {
      if (md.w !== m.width || md.h !== m.height) continue;
      if (!best || Math.abs(md.hz - m.refresh) < Math.abs(best.hz - m.refresh))
        best = md;
    }
    return best;
  }

  // logical size on the layout (scale + 90°/270° rotations)
  function logical(m, w, h) {
    const rot = (m.transform % 2) === 1;
    const lw = Math.round((rot ? h : w) / m.scale);
    const lh = Math.round((rot ? w : h) / m.scale);
    return { w: lw, h: lh };
  }

  // monitor -> rule object for monitors.py
  function toRule(m) {
    const cur = root.currentMode(m);
    const mode = cur ? cur.str
        : (m.width > 0 ? m.width + "x" + m.height + "@" + m.refresh.toFixed(2)
                       : "preferred");
    return {
      name: m.name, disabled: m.disabled, mode: mode,
      x: m.x, y: m.y, scale: m.scale, transform: m.transform, mirror: m.mirror
    };
  }

  function currentRules() { return root.monitors.map(root.toRule); }

  // shift every position so the layout starts at 0,0
  function normalize(rules) {
    const on = rules.filter(r => !r.disabled);
    if (!on.length) return rules;
    const mx = Math.min(...on.map(r => r.x));
    const my = Math.min(...on.map(r => r.y));
    for (const r of on) { r.x -= mx; r.y -= my; }
    return rules;
  }

  function sizeOf(rule) {
    const m = root.find(rule.name);
    const r = /^(\d+)x(\d+)/.exec(rule.mode);
    if (!m || !r) return { w: 1920, h: 1080 };
    return root.logical(m, +r[1], +r[2]);
  }

  // ----- actions -----------------------------------------------------------

  // switch resolution and/or refresh rate (on probation)
  function setMode(name, modeStr) {
    if (root.pending) root.keep();
    const rules = root.currentRules();
    const r = rules.find(x => x.name === name);
    if (!r || r.disabled || r.mode === modeStr) return;
    const before = root.sizeOf(r);
    r.mode = modeStr;
    const after = root.sizeOf(r);
    // neighbours beyond the right / bottom edge follow the new size
    const dw = after.w - before.w, dh = after.h - before.h;
    for (const o of rules) {
      if (o === r || o.disabled) continue;
      if (dw && o.x >= r.x + before.w) o.x += dw;
      if (dh && o.y >= r.y + before.h) o.y += dh;
    }
    root.previous = root.currentRules();
    root.pendingOutput = name;
    root.run(root.normalize(rules), false, true);
  }

  // place `name` on one side of `anchorName`: left | right | above | below
  function place(name, anchorName, side) {
    if (root.pending) root.keep();
    const rules = root.currentRules();
    const r = rules.find(x => x.name === name);
    const a = rules.find(x => x.name === anchorName);
    if (!r || !a || r.disabled || a.disabled) return;
    const sr = root.sizeOf(r), sa = root.sizeOf(a);
    if (side === "left")       { r.x = a.x - sr.w; r.y = a.y; }
    else if (side === "right") { r.x = a.x + sa.w; r.y = a.y; }
    else if (side === "above") { r.y = a.y - sr.h; r.x = a.x; }
    else if (side === "below") { r.y = a.y + sa.h; r.x = a.x; }
    root.run(root.normalize(rules), true, false);
  }

  // which side of `anchorName` the monitor sits on now ("" if unclear)
  function sideOf(name, anchorName) {
    const r = root.find(name), a = root.find(anchorName);
    if (!r || !a || r.disabled || a.disabled) return "";
    const sr = root.logical(r, r.width, r.height);
    const sa = root.logical(a, a.width, a.height);
    if (r.x >= a.x + sa.w) return "right";
    if (r.x + sr.w <= a.x) return "left";
    if (r.y >= a.y + sa.h) return "below";
    if (r.y + sr.h <= a.y) return "above";
    return "";
  }

  // turn an output on / off (never the last one)
  function setEnabled(name, on) {
    if (root.pending) root.keep();
    const rules = root.currentRules();
    const r = rules.find(x => x.name === name);
    if (!r || r.disabled === !on) return;
    if (!on && root.enabledCount() <= 1) {
      root.error = "Não dá para desligar o único monitor ativo";
      return;
    }
    r.disabled = !on;
    if (on) {
      const m = root.find(name);
      // a disabled output reports no size: fall back to its best mode
      if (!/^\d+x\d+@/.test(r.mode) || m.width <= 0) {
        const best = root.resolutions(m)[0];
        const hz = best ? root.rates(m, best.w, best.h)[0] : null;
        r.mode = hz ? hz.str : "preferred";
      }
      // to the right of everything that is on
      let right = 0;
      for (const o of rules) {
        if (o === r || o.disabled) continue;
        right = Math.max(right, o.x + root.sizeOf(o).w);
      }
      r.x = right;
      r.y = 0;
      r.mirror = "";
    }
    root.run(root.normalize(rules), true, false);
  }

  function keep() {
    if (!root.pending) return;
    countdown.stop();
    root.pending = false;
    root.previous = null;
    root.run(root.currentRules(), true, false);
  }

  function revert() {
    if (!root.pending) return;
    countdown.stop();
    root.pending = false;
    const prev = root.previous;
    root.previous = null;
    if (prev) root.run(prev, true, false);
  }

  Timer {
    id: countdown
    interval: 1000
    repeat: true
    onTriggered: {
      root.secondsLeft--;
      if (root.secondsLeft <= 0) root.revert();
    }
  }

  // ----- running monitors.py -----------------------------------------------
  property var queue: []

  function run(rules, persist, probation) {
    root.error = "";
    const cmd = ["python3", root.script, "apply", JSON.stringify(rules)];
    if (persist) cmd.push("--persist");
    root.queue = root.queue.concat([{ cmd: cmd, probation: probation }]);
    root.next();
  }

  property bool lastProbation: false

  function next() {
    if (applier.running || !root.queue.length) return;
    const job = root.queue[0];
    root.queue = root.queue.slice(1);
    root.lastProbation = job.probation;
    root.busy = true;
    applier.command = job.cmd;
    applier.running = true;
  }

  Process {
    id: applier
    stderr: StdioCollector { id: applyErr; waitForEnd: true }
    onExited: (code) => {
      root.busy = false;
      if (code !== 0) {
        root.error = applyErr.text.trim() || ("monitors.py saiu com " + code);
        if (root.lastProbation) { root.pending = false; root.previous = null; }
      } else if (root.lastProbation) {
        root.secondsLeft = root.confirmSecs;
        root.pending = true;
        countdown.restart();
      }
      settle.restart();
      root.next();
    }
  }

  // outputs take a moment to modeset; read the result after that
  Timer { id: settle; interval: 700; onTriggered: root.refresh() }

  // hotplug / external changes
  Connections {
    target: Hyprland
    function onRawEvent(ev) {
      const n = ev.name;
      if (n === "monitoradded" || n === "monitoraddedv2"
          || n === "monitorremoved" || n === "monitorremovedv2"
          || n === "configreloaded")
        settle.restart();
    }
  }

  // ----- Keep / Revert prompt ---------------------------------------------
  PanelWindow {
    id: confirmWin

    visible: root.pending
    screen: {
      for (const s of Quickshell.screens)
        if (s.name === root.pendingOutput) return s;
      return Quickshell.screens.length ? Quickshell.screens[0] : null;
    }
    // no anchors: the layer surface is centred on its output
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-display-confirm"
    exclusionMode: ExclusionMode.Ignore
    implicitWidth: 360
    implicitHeight: 118
    color: "transparent"

    Rectangle {
      anchors.fill: parent
      radius: 8
      color: Theme.bg
      border.color: Theme.live

      Column {
        anchors.centerIn: parent
        spacing: 10

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: "\uf108  Manter esta resolução?"
          font.family: Theme.font
          font.pixelSize: 14
          font.bold: true
          color: Theme.text
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: root.pendingOutput + " volta ao modo anterior em " + root.secondsLeft + "s"
          font.family: Theme.font
          font.pixelSize: 11
          color: Theme.muted
        }

        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 8
          TextButton { label: "Reverter"; onClicked: root.revert() }
          TextButton { label: "Manter"; accent: true; onClicked: root.keep() }
        }
      }
    }
  }

  Component.onCompleted: root.refresh()
}
