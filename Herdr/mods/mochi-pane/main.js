// Adapted from herdrdev/herdr-app's terminals-pane (Apache-2.0).
// Modified for local status matching, pane geometry and supervisor visits.

import { View, div, svg, image } from "gpui-kit";
import { h_flex } from "gpui-base";
import { panes, props, run, home, checking, focused, agents, terminalRows, settings, window as win, readTextFile, writeTextFile } from "herdr";


function folder(cwd) {
  if (!cwd) return "";
  const h = home();
  return cwd === h ? "~" : cwd.startsWith(h + "/") ? "~" + cwd.slice(h.length) : cwd;
}

// The only data retained from the last 16 visible rows is a cell location.
function locate(p) {
  if (p.scroll?.from_bottom > 0) return null;
  const total = p.scroll ? p.scroll.offset + p.scroll.len : terminalRows(p.terminal, 0, 0)?.total;
  if (!total) return null;
  const count = Math.min(16, p.scroll?.len ?? total, total);
  const rows = terminalRows(p.terminal, total - count, count)?.rows ?? [];
  for (let i = rows.length - 1; i >= 0; i--) {
    const line = rows[i].cells.map(c => c.text || " ").join("");
    const status = /waiting\s+for\s+(?:the\s+)?ai\b|\b(?:working|thinking|generating|reasoning|planning|running)\b/i.exec(line);
    const interrupt = /\besc\s+(?:to\s+)?(?:interrupt|cancel)\b/i.test(line);
    if (interrupt || (status && status.index < 14)) {
      // OpenCode right-aligns its interrupt shortcut. Aim at the activity on
      // that same row rather than trying to stand beyond the pane's edge.
      const index = status && status.index < 14 ? status.index : line.search(/\S/);
      // JS indices count UTF-16 units; Herdr omits wide-character spacer cells.
      let units = 0, col = 0;
      for (const cell of rows[i].cells) {
        if (units >= index) break;
        units += (cell.text || " ").length;
        col += cell.wide ? 2 : 1;
      }
      return {row: rows.length - i - 1, col};
    }
  }
  return null;
}

export default class TerminalsPane extends View {
  init(_props, cx) {
    if (checking()) return;
    this.root = home() + "/Library/Application Support/Mochi Dock/";
    cx.timer.every(250, cx => this.poll(cx));
  }

  aim(p, group) {

    const config = settings();
    const z = config.zoom || 1;
    const viewport = window.viewport_size();
    const size = { width: viewport.width ?? viewport[0], height: viewport.height ?? viewport[1] };
    const gap = 8*z;
    const top = 52*z;
    const inset = 6*z;
    const width = group.length === 1 ? size.width - 2*inset :
      this.size?.width || (size.width - 2*inset - (group.length-1)*gap)/group.length;
    const stacked = group.length > 1 && width > size.width*0.93;
    const index = group.findIndex(q => q.pane === p.pane);
    const height = (size.height - top - inset + gap) / (stacked ? group.length : 1);
    const box = group.length > 1 ? this.box : null;
    const left = box?.x ?? inset + (stacked ? 0 : index*(width+gap));
    const y = box?.y ?? top + (stacked ? index*height : 0);
    let bottom = size.height - inset;
    let measuredBelow = false;
    try {
      for (const q of group) {
        if (q.pane === p.pane) continue;
        const b = JSON.parse(window.sessionStorage.getItem("mochi-"+q.pane) || "null");
        if (b && b.y > y+10 && b.x < left+width-4 && b.x+b.width > left+4) {
          bottom = Math.min(bottom,b.y-gap);
          measuredBelow = true;
        }
      }
    } catch (_) {}
    if (stacked && !measuredBelow && index < group.length-1)
      bottom = Math.min(bottom,y+height-gap);
    let cell = null;
    try { cell = locate(p); } catch (_) {}
    const padding = config.terminal_padding;
    const [px, py] = Array.isArray(padding) ? padding : [padding, padding];
    const padX = (Number.isFinite(px) ? px : 10)*z;
    const padY = (Number.isFinite(py) ? py : 6)*z;
    const room = bottom-y-38*z-2*padY;
    const line = p.scroll?.len ? room/p.scroll.len : 19*z*(config.terminal_line_height || 1);
    if (room < 88 || width < 165) return null;
    const targetX = left + padX + ((cell?.col ?? 0)+0.5)*9*z*(config.terminal_cell_width || 1);
    const targetY = bottom-padY-((cell?.row ?? 0)+0.5)*line;
    // Never move the ring to a different row to fit the cat.
    if (!cell || !Number.isFinite(targetX + targetY) ||
        targetX + 120 > left + width || targetY < y+38*z+80)
      return {x:0,y:0,matched:false};
    return {x:targetX,y:targetY,matched:true};
  }

  poll(cx) {
    if (this.pending) return;
    const pane = props()?.pane;
    const focus = focused();
    const visible = win()?.visible && focus ? panes().filter(p => p.tab === focus.tab) : [];
    const zoom = visible.find(p => p.zoomed);
    const busy = (zoom ? [zoom] : visible).filter(p =>
      p.terminal && !(p.scroll?.from_bottom > 0) && p.status === "working" && !(p.focused && focus.shown && focus.shown !== p.terminal));
    const self = busy.find(p => p.pane === pane);
    if (!self || self.scroll?.from_bottom > 0) return;
    // One visible header publishes the group. No titles, paths, or terminal rows cross the bridge.
    const now = Date.now();
    const states = agents();
    const jobs = busy.map(p => {
      const agent = states.find(a => a.pane === p.pane && a.status === "working");
      return { pane: p.pane, terminal: p.terminal, since: agent?.since ?? null };
    });
    this.pending = true;
    cx.spawn(async cx => {
      try {
        if (busy[0] === self && (!this.sent || now - this.sent >= 500)) {
          const path = this.root + "active.json";
          const old = await readTextFile(path);
          await writeTextFile(path, JSON.stringify({ time: now, jobs }), old);
          this.sent = now;
        }
        const v = JSON.parse(await readTextFile(this.root + "visit.json") || "null");
        const scout = v?.scouts?.slice(0,2).findIndex(j => j.pane === pane) ?? -1;
        const target = scout < 0 ? v : v.scouts[scout];
        if (target && target.pane === pane && target.terminal === self.terminal &&
            (target.since ?? null) === jobs.find(j => j.pane === pane).since && now < v.end) {
          const point = this.aim(self, zoom ? [zoom] : visible);
          if (point) {
            const path = this.root + (scout < 0 ? "aim.json" : `scout-${scout}.json`);
            const old = await readTextFile(path);
            await writeTextFile(path, JSON.stringify({...point, start:v.start, time:now}), old);
          }
        }
      } catch (_) {
        // A stale or missing position suppresses the overlay.
      } finally { this.pending = false; }
    });
  }

  me() {
    return panes().find((p) => p.pane === props()?.pane);
  }

  button(id, icon, command, args) {
    return div()
      .id(id)
      .p(4)
      .rounded(5)
      .text_color("#5d6168")
      .cursor_pointer()
      .hover((s) => s.bg("#ffffff0d").text_color("#d6d8db"))
      .on_click((_e, cx) => {
        cx.stop_propagation();
        run(command, args);
      })
      .child(svg(`mods/pane/${icon}.svg`).size(15));
  }

  render() {
    const p = this.me();
    if (!p) return div();
    const pane = p.pane;
    const g = p.program;
    const where = folder(p.cwd);
    // Shells often put the folder in their title already.
    const title = p.title || "shell";
    const dir = where && !title.includes(where) && !/^[~/]/.test(title) ? where : "";
    return h_flex()
      .id(`tm-head-${pane}`)
      .size_full()
      .on_size_change(size => { this.size = size; this.box = null; })
      .on_window_mouse_move(e => {
        const b = e.bounds;
        if (!b || (this.box?.x === b.x && this.box?.y === b.y && this.box?.width === b.width)) return;
        this.box = {x:b.x, y:b.y, width:b.width};
        try { window.sessionStorage.setItem("mochi-"+pane, JSON.stringify(this.box)); } catch (_) {}
      })
      .pl(12)
      .pr(8)
      .gap(8)
      .items_center()
      .text_size(14)
      .on_click(() => run("pane.focus", { pane }))
      .when(Boolean(g?.icon), (el) =>
        el.child(g.tint ? svg(g.icon).size(16).flex_none().text_color("#d6d8db") : image(g.icon).w(15).h(15).flex_none()),
      )
      .child(div().flex_none().max_w(320).truncate().font_semibold().text_color(p.focused ? "#e8e9eb" : "#a9adb3").child(title))
      .child(div().flex_1().truncate().text_color("#8b8f95").child(dir))
      .child(this.button(`th-r-${pane}`, "split-right", "pane.split", { direction: "right", pane }))
      .child(this.button(`th-d-${pane}`, "split-down", "pane.split", { direction: "down", pane }))
      .child(this.button(`th-z-${pane}`, p.zoomed ? "unzoom" : "zoom", "pane.zoom", { pane }))
      .child(this.button(`th-x-${pane}`, "close", "pane.close", { pane }));
  }
}
