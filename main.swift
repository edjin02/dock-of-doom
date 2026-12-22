import AppKit
import ImageIO

struct Walkway {
  struct Display {
    let id: CGDirectDisplayID
    let frame, visible: CGRect

    func reserved(_ edge: String) -> CGFloat {
      switch edge {
      case "left": return visible.minX - frame.minX
      case "right": return frame.maxX - visible.maxX
      default: return visible.minY - frame.minY
      }
    }
  }
  let display: CGDirectDisplayID
  let horizontal: ClosedRange<CGFloat>
  let floor: CGFloat
  var edge = "bottom"
  var rise: CGFloat = 0

  static func current(petWidth: CGFloat, previous: Walkway?) -> Walkway? {
    guard let primary = NSScreen.screens.first else { return nil }
    let displays = NSScreen.screens.compactMap { screen -> Display? in
      guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
      else { return nil }
      return Display(id: id.uint32Value, frame: screen.frame, visible: screen.visibleFrame)
    }
    let edge = UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation") ?? "bottom"
    return resolve(displays, edge: edge, petWidth: petWidth, previous: previous,
      dock: visibleDock(primaryTop: primary.frame.maxY, petWidth: petWidth))
  }

  static func resolve(_ displays: [Display], edge: String, petWidth: CGFloat,
    previous: Walkway?, dock: CGRect?) -> Walkway? {
    guard let primary = displays.first else { return nil }
    if edge == "bottom", let dock,
      let screen = displays.first(where: { $0.frame.contains(CGPoint(x: dock.midX, y: dock.midY)) }) {
      let padding = petWidth * 0.47
      return Walkway(
        display: screen.id,
        horizontal: (dock.minX + padding)...(dock.maxX - padding),
        floor: dock.maxY - 1)
    }

    // Dock's window is not always exposed. Ignore the menu bar at the top.
    // During a handoff both screens can briefly have the same inset.
    let last = displays.first { $0.id == previous?.display } ?? primary
    let screen = displays.reduce(last) { best, candidate in
      candidate.reserved(edge) > best.reserved(edge) ? candidate : best
    }
    let visible = screen.visible
    if edge == "left" || edge == "right" {
      let inset = min(visible.width / 2, petWidth * 0.6)
      let x = edge == "left" ? visible.minX + inset : visible.maxX - inset
      let rise = max(0, min(720, visible.height * 0.65, visible.height - 140))
      return Walkway(display: screen.id, horizontal: x...x,
        floor: visible.midY - (rise + 68) / 2, edge: edge, rise: rise)
    }
    let halfSpan = max(0, min(360, visible.width * 0.29, (visible.width - petWidth) / 2))
    return Walkway(
      display: screen.id,
      horizontal: (visible.midX - halfSpan)...(visible.midX + halfSpan),
      floor: visible.minY + 5)
  }

  private static func visibleDock(primaryTop: CGFloat, petWidth: CGFloat) -> CGRect? {
    let windows =
      CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements],
        kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.compactMap { entry -> CGRect? in
      guard entry[kCGWindowOwnerName as String] as? String == "Dock",
        (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0,
        let rawBounds = entry[kCGWindowBounds as String] as? [String: Any],
        let bounds = CGRect(dictionaryRepresentation: rawBounds as CFDictionary)
      else { return nil }
      // Window Server and AppKit measure vertical positions from opposite edges.
      return CGRect(
        x: bounds.minX, y: primaryTop - bounds.maxY,
        width: bounds.width, height: bounds.height)
    }.first { bounds in
      guard
        let screen = NSScreen.screens.first(where: {
          $0.frame.contains(CGPoint(x: bounds.midX, y: bounds.midY))
        })
      else { return false }
      return bounds.width > 2 * petWidth && bounds.height >= 24 && bounds.height < 180
        && abs(bounds.minY - screen.frame.minY) < 20
    }
  }
}

struct DockTransfer {
  private(set) var current: Walkway?
  private var target: Walkway?
  private(set) var presence = 1.0

  mutating func observe(_ next: Walkway?, animate: Bool) {
    guard animate, let next, let current,
      current.display != next.display || current.edge != next.edge else {
      if !animate || next == nil { presence = 1 }
      self.current = next
      target = nil
      return
    }
    target = next
  }

  @discardableResult
  mutating func step(_ dt: Double) -> Bool {
    if let target {
      presence = max(0, presence - dt / 0.35)
      if presence == 0 {
        current = target
        self.target = nil
      }
      return true
    }
    guard presence < 1 else { return false }
    presence = min(1, presence + dt / 0.35)
    return true
  }
}

final class PetPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

@MainActor
final class MochiApp: NSObject, NSApplicationDelegate {
  private let petSize = NSSize(width: 69, height: 68)
  private var stage: Stage!
  private var lastPower: Power?
  private var cooldown = Double.random(in: 8...16)
  private var duration = Double.infinity
  private var routePhase = 0.0
  private var progress: Double { (1 - cos(routePhase)) / 2 }
  private lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private var visibilityItem: NSMenuItem?
  private var pauseItem: NSMenuItem?
  private var panel: PetPanel?
  private var timer: Timer?
  private var dockTransfer = DockTransfer()
  private var floorY: Double?
  private var nextLayout = 0.0
  private var lastTick = 0.0
  private let supervisor = Supervisor()
  private var personality = Personality(now: Date().timeIntervalSince1970, defaults: .standard)
  private var nextMood = 0.0
  private var nextSpeech = 15.0
  private var lastInspection = 0.0
  private var decrees = true
  private var scouts: [(PetPanel, ScoutView)] = []
  private var supervise = true
  private var randomJumps = true
  private var jumpDelay = Double.random(in: 60...180)
  private var destination: CGPoint?
  private var popStart: Double?

  private let spell = JudgmentView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
  private lazy var spellPanel = makePanel(spell)
  private var spellStart: Double?
  private var herdrVisible: Bool { supervise && supervisor.visible }
  private var judgment = JudgmentTimer()
  private var fadeOnHover = true
  private var pressed = false
  private var dragOrigin: CGPoint?
  private var requested = false

  private var remote = false
  private var arriving = false
  private var paused = false
  private var hidden = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard let stage = Stage(resources: .main) else {
      let alert = NSAlert()
      alert.messageText = "Doomnyan couldn’t load"
      alert.informativeText = "The app’s sprite sheet is missing or damaged."
      alert.runModal()
      NSApp.terminate(nil)
      return
    }
    self.stage = stage
    let defaults = UserDefaults.standard
    defaults.register(defaults: ["AI Supervisor": false, "Random Teleportation": true,
      "Royal Decrees": true, "Doombots": true, "Fade on Hover": true])
    fadeOnHover = defaults.bool(forKey: "Fade on Hover")
    stage.bots = defaults.bool(forKey: "Doombots")
    decrees = defaults.bool(forKey: "Royal Decrees")
    stage.mood = personality.mood
    supervise = defaults.bool(forKey: "AI Supervisor")
    randomJumps = defaults.bool(forKey: "Random Teleportation")
    if supervise { connect() }
    configureMenu()
    configurePanel()
    startTimer()
  }

  func applicationWillTerminate(_ notification: Notification) {
    timer?.invalidate()
    UserDefaults.standard.set(personality.mood.rawValue, forKey: "Mood")
    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "MoodLastSeen")
    supervisor.cancel()
  }

  func verify(_ stage: Stage) {
    self.stage = stage
    let primary = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    let secondary = CGRect(x: -1920, y: -300, width: 1920, height: 1080)
    func layout(_ first: CGFloat, _ second: CGFloat, _ previous: Walkway? = nil,
      dock: CGRect? = nil) -> Walkway {
      Walkway.resolve([
        .init(id: 1, frame: primary, visible: primary.divided(atDistance: first, from: .minYEdge).remainder),
        .init(id: 2, frame: secondary, visible: secondary.divided(atDistance: second, from: .minYEdge).remainder)
      ], edge: "bottom", petWidth: 69, previous: previous, dock: dock)!
    }
    let home = layout(87, 0)
    let right = Walkway.resolve([
      .init(id: 1, frame: primary, visible: primary),
      .init(id: 2, frame: secondary, visible: secondary.divided(atDistance: 61, from: .maxXEdge).remainder)
    ], edge: "right", petWidth: 69, previous: home, dock: nil)!
    precondition(right.display == 2 && right.horizontal.upperBound < -95 && right.rise > 0)
    let away = layout(0, 72, home)
    precondition(home.display == 1 && away.display == 2 && away.floor == -223)
    precondition(away.horizontal.upperBound < 0 && layout(0, 0, away).display == 2)
    let revealed = CGRect(x: -1320, y: -300, width: 720, height: 65)
    precondition(layout(0, 0, home, dock: revealed).floor == -236)
    var move = DockTransfer()
    move.observe(home, animate: false)
    move.observe(away, animate: true)
    move.step(0.2)
    precondition(move.current?.display == 1 && move.presence < 1)
    move.observe(away, animate: true)
    move.step(0.16)
    precondition(move.current?.display == 2 && move.presence == 0)
    move.step(0.35)
    precondition(move.presence == 1 && !move.step(0.01))
    move.observe(home, animate: true)
    move.step(0.15)
    move.observe(away, animate: true)
    move.step(0.35)
    precondition(move.current?.display == 2 && move.presence == 1)
    move.observe(home, animate: false)
    precondition(move.current?.display == 1 && !move.step(0.01))
    print("Dock display, portal handoff and reversal checks passed")
    let ctx = CGContext(
      data: nil, width: 1152, height: 2640, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: 2, y: 2)
    for (row, power) in Power.allCases.enumerated() {
      for (column, instant) in [0.55, 2.0, 3.3].enumerated() {
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(column * 192 + 96), y: CGFloat((9 - row) * 132) + 6)
        ctx.scaleBy(x: 1, y: -1)
        stage.power = power
        stage.time = instant
        stage.clock = instant
        stage.hover = power == .idle ? 1 : 0
        stage.drift = stage.hover * sin(instant)
        stage.strength = power == .idle ? 0 : ease(instant / 0.65)
        stage.render(ctx)
        ctx.restoreGState()
      }
    }
    let data = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(
      using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: "/tmp/mochi-powers.png"))
    start(.idle)
    cooldown = 10
    stage.hover = 0
    for _ in 0..<120 { advance(1 / 60, 500) }
    precondition(stage.hover == 1 && progress > 0)
    var count = 0
    for _ in 0..<6000 {
      let previous = stage.power
      let last = lastPower
      advance(0.1, 500)
      precondition((0...1).contains(progress))
      if previous == .idle && stage.power != .idle {
        precondition(stage.power != last)
        count += 1
      } else if previous != .idle && stage.power == .idle {
        precondition((45...90).contains(cooldown))
      }
    }
    precondition(count >= 4)
    show(.cool)
    precondition(stage.power == .cool)
    togglePause()
    precondition(paused)
    togglePause()
    toggleVisibility()
    precondition(hidden)
    var queue = Queue()
    let older = Job(pane: "left", terminal: "t1", since: 1000)
    let newer = Job(pane: "right", terminal: "t2", since: 2000)
    precondition(spell.ready)
    var trigger = JudgmentTimer()
    let task = Job(pane: "a", terminal: "b", since: nil)
    precondition(trigger.candidate([task, older], now: 300999, manual: false) == nil)
    precondition(trigger.candidate([task, newer, older], now: 301000, manual: false) == older)
    trigger.markFired(older)
    precondition(trigger.candidate([], now: 302000, manual: false) == nil)
    precondition(trigger.candidate([older], now: 601000, manual: false) == nil)
    precondition(trigger.candidate([older, newer], now: 601000, manual: false) == newer)
    var personality = Personality(now: 1)
    precondition(personality.mood == .royal)
    for (time, expected) in [(2.0, Mood.curious), (61, .impatient), (181, .furious)] {
      personality.update(now: time, hour: 12, jobs: [older])
      precondition(personality.mood == expected)
    }
    personality.update(now: 182, hour: 12, jobs: [])
    personality.update(now: 208, hour: 12, jobs: [])
    precondition(personality.mood == .royal)
    personality.update(now: 800, hour: 12, jobs: [])
    precondition(personality.mood == .sleepy)
    for mood in Mood.allCases {
      for working in [true, false] {
        let first = mood.decree(working: working, previous: nil)
        precondition(mood.decree(working: working, previous: first) != first)
      }
    }
    queue.update([newer, older], now: 3000)
    precondition(queue.next(5999) == nil && queue.next(7000) == older)
    let first = queue.schedule(older, now: 7000)
    var patrol = first
    patrol.scouts = [newer]
    let payload = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(patrol)) as! [String: Any]
    precondition((payload["scouts"] as? [[String: Any]])?.first?["pane"] as? String == newer.pane)
    precondition(queue.next(7000) == newer)
    let second = queue.schedule(newer, now: 13000)
    precondition(second.style != first.style && queue.next(first.end + 44999) == nil)
    queue.update([older], now: 20000)
    precondition(queue.next(first.end + 90000) == older)
    queue.update([], now: 20001)
    precondition(queue.next(200000) == nil)
    precondition(Self.popPresence(Self.fade) == 0 && Self.popPresence(Self.returnAt) == 0)
    for i in 0...300 {
      precondition(Self.popPresence(2 * Self.fade + Double(i) / 100) == 1)
    }
    precondition(Self.popPresence(Self.popEnd) == 1)
    for target in [CGPoint(x: -900, y: 400), CGPoint(x: 500, y: -300), CGPoint(x: 900, y: 1400)] {
      let anchor = Self.castAnchor(target, primaryTop: 1117)
      precondition(anchor.x - 80 == target.x && 1117 - (anchor.y - 7 + 6 + 6) == target.y)
    }
    ctx.clear(CGRect(x: 0, y: 0, width: 576, height: 1320))
    for i in 0..<4 {
      ctx.saveGState()
      ctx.translateBy(x: CGFloat(150 + i % 2 * 250), y: CGFloat(40 + i / 2 * 130))
      ctx.scaleBy(x: -1, y: -1)
      stage.renderCast(ctx, style: i, t: [0.28, 1.0, 2.8, 3.1][i], matched: true)
      ctx.restoreGState()
    }
    let strip = ctx.makeImage()!.cropping(to: CGRect(x: 0, y: 2100, width: 1000, height: 540))!
    try! NSBitmapImageRep(cgImage: strip).representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "/tmp/mochi-casts.png"))
    print("Motion, pop timing, moods, decrees, scouts and agent queue checks passed")
  }

  func preview(_ stage: Stage, directory: URL) throws {
    for (index, time) in [2.15, 3.0, 4.75, 0.53].enumerated() {
      let ctx = CGContext(data: nil, width: 680, height: 300, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.scaleBy(x: 2, y: 2)
      spell.feet = CGPoint(x: 80, y: 10)
      spell.target = CGPoint(x: 310, y: 102)
      spell.elapsed = time
      spell.zap = index == 3
      spell.render(ctx)
      let image = NSBitmapImageRep(cgImage: ctx.makeImage()!)
      try image.representation(using: .png, properties: [:])!.write(
        to: directory.appendingPathComponent("judgment-\(index).png"))
    }
    for frame in 0..<76 {
      let t = Double(frame) / 16
      let context = CGContext(data: nil, width: 480, height: 300, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      context.setFillColor(NSColor(srgbRed: 0.04, green: 0.08, blue: 0.09, alpha: 1).cgColor)
      context.fill(CGRect(x: 0, y: 0, width: 480, height: 300))
      context.translateBy(x: 260, y: 52)
      context.scaleBy(x: -2.5, y: -2.5)
      stage.clock = t
      stage.renderCast(context, style: 2, t: t, matched: true)
      let image = NSBitmapImageRep(cgImage: context.makeImage()!)
      try image.representation(using: .png, properties: [:])!.write(
        to: directory.appendingPathComponent(String(format: "%03d.png", frame)))
    }
  }

  private func configureMenu() {
    if let button = statusItem.button {
      button.image = NSImage(
        systemSymbolName: "pawprint.fill", accessibilityDescription: "Doomnyan")
      button.toolTip = "Doomnyan"
      button.setAccessibilityLabel("Doomnyan")
    }
    let menu = NSMenu()
    visibilityItem = addItem("Hide Doomnyan", action: #selector(toggleVisibility), to: menu)
    pauseItem = addItem("Pause Doomnyan", action: #selector(togglePause), to: menu)
    for (key, enabled) in [("Fade on Hover", fadeOnHover), ("AI Supervisor", supervise), ("Random Teleportation", randomJumps),
      ("Royal Decrees", decrees), ("Doombots", stage.bots)] {
      addItem(key, action: #selector(option(_:)), to: menu).state = enabled ? .on : .off
    }
    let powers = NSMenu(title: "Doom Powers")
    for (index, power) in Power.allCases.enumerated() {
      addItem(power.rawValue, action: #selector(performPower(_:)), to: powers).tag = index
    }
    addItem("Doom’s Judgment", action: #selector(unleash), to: powers)
    addItem("Teleport", action: #selector(teleport), to: powers)
    addItem("Summon Doombots", action: #selector(summon), to: powers)
    addItem("Issue Royal Decree", action: #selector(proclaim), to: powers)
    let root = menu.addItem(withTitle: powers.title, action: nil, keyEquivalent: "")
    root.submenu = powers
    menu.addItem(.separator())
    addItem("Quit Doomnyan", action: #selector(quit), to: menu, key: "q")
    statusItem.menu = menu
  }

  @discardableResult
  private func addItem(
    _ title: String, action: Selector, to menu: NSMenu,
    key: String = ""
  ) -> NSMenuItem {
    let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
    item.target = self
    return item
  }

  private func makePanel(_ view: NSView) -> PetPanel {
    let panel = PetPanel(
      contentRect: view.bounds,
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.title = "Doomnyan"
    panel.level = .floating
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
    view.wantsLayer = true
    view.layerContentsRedrawPolicy = .onSetNeedsDisplay
    panel.contentView = view
    return panel
  }

  private func configurePanel() {
    panel = makePanel(stage)
    for _ in 0..<2 {
      let view = ScoutView(frame: NSRect(x: 0, y: 0, width: 56, height: 56))
      scouts.append((makePanel(view), view))
    }
  }

  private func hideScouts() {
    for (window, _) in scouts where window.isVisible { window.orderOut(nil) }
  }

  private func patrol(screen: NSScreen, time: Double) {
    stage.awayBots = supervisor.scouts.count
    for (i, pair) in scouts.enumerated() {
      let (window, view) = pair
      guard stage.bots, let point = supervisor.scouts[i], (0...4.75).contains(time) else {
        if window.isVisible { window.orderOut(nil) }
        continue
      }
      view.time = time
      view.needsDisplay = true
      window.setFrameOrigin(NSPoint(x: point.x + 27, y: screen.frame.maxY - point.y + 5))
      if !window.isVisible { window.orderFrontRegardless() }
    }
  }

  private func startTimer() {
    lastTick = ProcessInfo.processInfo.systemUptime
    let timer = Timer(
      timeInterval: 1.0 / 60, target: self, selector: #selector(tick),
      userInfo: nil, repeats: true)
    timer.tolerance = 0.001
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    tick()
  }

  // Quartz uses the primary display's top left, even for windows on other displays.
  // The mirrored ring is 80 points left and 12 points above the panel bottom.
  private static func castAnchor(_ target: CGPoint, primaryTop: CGFloat) -> CGPoint {
    CGPoint(x: target.x + 80, y: primaryTop - target.y - 5)
  }

  @objc private func tick() {
    let now = ProcessInfo.processInfo.systemUptime
    let delta = min(0.4, max(0, now - lastTick))
    lastTick = now
    guard !hidden, let panel else { return }

    let oldDisplay = dockTransfer.current?.display
    let oldEdge = dockTransfer.current?.edge
    if now >= nextLayout {
      let next = Walkway.current(petWidth: petSize.width, previous: dockTransfer.current)
      dockTransfer.observe(next, animate: !paused && panel.isVisible && popStart == nil
        && supervisor.visit == nil && !remote && !arriving)
      nextLayout = now + 0.2
    }
    let transferring = dockTransfer.step(delta)
    guard let walkway = dockTransfer.current else {
      stopSpell()
      hideScouts()
      panel.orderOut(nil)
      return
    }

    if oldDisplay != walkway.display || oldEdge != walkway.edge { floorY = walkway.floor }
    let span = walkway.horizontal.upperBound - walkway.horizontal.lowerBound
    let distance = max(span, walkway.rise)
    let pointer = NSEvent.mouseLocation
    if !paused && supervise { supervisor.poll(Supervisor.now) }
    if transferring { stopSpell() }
    if !paused && react(now, pointer, panel, transferring) { return }
    let nearby = panel.frame.insetBy(dx: -24, dy: -24).contains(pointer)
    let opacity: CGFloat = fadeOnHover && nearby ? 0.18 : 1
    if abs(panel.alphaValue - opacity) > 0.001 {
      panel.alphaValue += (opacity - panel.alphaValue) * min(1, delta * 14)
    }
    if transferring {
      stage.clock += delta
      stage.presence = dockTransfer.presence
      stage.needsDisplay = true
    } else if !paused {
      travel(delta, distance)
      stage.needsDisplay = true
    }
    let center = walkway.horizontal.lowerBound + progress * span
    let previous = floorY ?? walkway.floor
    let floor = previous + (walkway.floor - previous) * (1 - exp(-delta * 18))
    floorY = floor
    var x = destination?.x ?? CGFloat(center)
    var y = destination?.y ?? (floor + progress * walkway.rise)
    stage.cast = nil
    if remote {
      guard let visit = supervisor.visit, let point = supervisor.aim,
        let screen = NSScreen.screens.first,
        herdrVisible
      else {
        hideScouts()
        panel.orderOut(nil)
        return
      }
      let anchor = Self.castAnchor(CGPoint(x: point.x, y: point.y), primaryTop: screen.frame.maxY)
      x = anchor.x
      y = anchor.y
      let time = (Supervisor.now - visit.start) / 1000
      stage.cast = (visit.style, time, point.matched)
      patrol(screen: screen, time: time)
      if time >= 0.45 && time < 1.1 && lastInspection != visit.start {
        lastInspection = visit.start
        if stage.clock >= nextSpeech - 50 { speak(working: true) }
      }
    } else { hideScouts() }
    let origin = NSPoint(
      x: (x - Stage.canvas.width / 2).rounded(), y: (y - 7).rounded())
    stage.offset = x - origin.x - Stage.canvas.width / 2
    if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    if !panel.isVisible { panel.orderFrontRegardless() }
  }

  private func react(_ now: Double, _ pointer: CGPoint, _ pet: PetPanel, _ transferring: Bool) -> Bool {
    let available = !transferring && !remote && !arriving && popStart == nil
      && supervisor.visit == nil && stage.presence == 1 && spellStart == nil && spell.ready
    let timestamp = Supervisor.now
    if available && pet.isVisible {
      if herdrVisible, let job = judgment.candidate(supervisor.jobs, now: timestamp, manual: requested) {
        judgment.attempting(job, now: timestamp)
        supervisor.aimJudgment(at: job, now: timestamp)
      }
      requested = false
    }
    var target = pointer
    let aiming = supervisor.visit?.judgment == true
    if aiming || (spellStart != nil && !spell.zap) {
      guard herdrVisible, let visit = supervisor.visit, visit.judgment,
        let screen = NSScreen.screens.first else {
        stopSpell()
        return false
      }
      guard let aim = supervisor.aim else {
        if spellStart == nil && timestamp - visit.start < 1500 { return true }
        stopSpell()
        return false
      }
      target = CGPoint(x: aim.x, y: screen.frame.maxY - aim.y)
      if spellStart == nil { judgment.markFired(visit.job) }
    }
    let down = NSEvent.pressedMouseButtons & 1 != 0
    let feet = CGPoint(x: pet.frame.midX + stage.offset, y: pet.frame.minY + 6)
    if !down || !available { dragOrigin = nil }
    let overPet = CGRect(x: feet.x-30, y: feet.y, width: 60, height: 72).contains(pointer)
    let interactive = available && pet.isVisible && !fadeOnHover
    let ignore = !interactive || !overPet
    if pet.ignoresMouseEvents != ignore { pet.ignoresMouseEvents = ignore }
    let clicked = interactive && stage.clicked
    stage.clicked = false
    if fadeOnHover && down && !pressed && available && pet.isVisible && overPet {
      dragOrigin = pointer
    }
    pressed = down
    let dragged = dragOrigin.map { hypot(pointer.x-$0.x, pointer.y-$0.y) >= 5 } ?? false
    if spellStart == nil && (aiming || (available && pet.isVisible && (dragged || clicked))) {
      spell.begin(zap: !aiming)
      spellStart = now
      dragOrigin = nil
      pet.orderOut(nil)
      hideScouts()
    }
    guard let start = spellStart else { return false }
    if spell.finished(after: now-start, buttonDown: down) {
      stopSpell()
      pet.alphaValue = 1
      return false
    }
    let frame = CGRect(x: min(feet.x,target.x), y: min(feet.y,target.y),
      width: abs(target.x-feet.x), height: abs(target.y-feet.y))
      .insetBy(dx: -100, dy: -150).integral
    let window = spellPanel
    if window.frame != frame { window.setFrame(frame, display: false) }
    spell.feet = CGPoint(x: feet.x-frame.minX, y: feet.y-frame.minY)
    spell.target = CGPoint(x: target.x-frame.minX, y: target.y-frame.minY)
    spell.needsDisplay = true
    if !window.isVisible { window.orderFrontRegardless() }
    return true
  }

  private func connect() {
    do { try supervisor.setup() } catch {
      NSLog("Mochi Herdr setup: %@", error.localizedDescription)
    }
  }

  @objc private func option(_ sender: NSMenuItem) {
    let enabled = sender.state != .on
    sender.state = enabled ? .on : .off
    UserDefaults.standard.set(enabled, forKey: sender.title)
    if sender.title == "Fade on Hover" {
      fadeOnHover = enabled
      panel?.ignoresMouseEvents = true
      dragOrigin = nil
      if !enabled { panel?.alphaValue = 1 }
    } else if sender.title == "AI Supervisor" {
      supervise = enabled
      if enabled { connect() } else { recall() }
    } else if sender.title == "Doombots" {
      stage.bots = enabled
      if !enabled { hideScouts(); stage.summonUntil = 0 }
    } else if sender.title == "Royal Decrees" {
      decrees = enabled
      if !enabled { stage.decree = nil }
    } else {
      randomJumps = enabled
      if !enabled { finishPop() }
    }
  }

  @objc private func unleash() {
    show(.idle)
    requested = true
  }

  private func stopSpell() {
    if spellStart != nil { spellPanel.orderOut(nil) }
    if supervisor.visit?.judgment == true { supervisor.cancel() }
    spellStart = nil
    dragOrigin = nil
    requested = false
  }

  private func recall() {
    panel?.ignoresMouseEvents = true
    stage.clicked = false
    stopSpell()
    if dockTransfer.presence < 1 {
      dockTransfer.observe(dockTransfer.current, animate: false)
      stage.presence = 1
      nextLayout = 0
    }
    hideScouts()
    stage.summonUntil = 0
    stage.decreeUntil = 0
    finishPop()
    if remote || supervisor.visit != nil {
      supervisor.cancel()
      remote = false
      arriving = true
      stage.presence = 0
    }
  }

  @objc private func teleport() {
    show(.idle)
    jumpDelay = 0
    manualJump = true
  }
  private var manualJump = false

  @objc private func summon() {
    show(.mystic)
    stage.summonUntil = stage.clock + 6
  }

  @objc private func proclaim() {
    show(.idle)
    speak(working: herdrVisible && !supervisor.jobs.isEmpty, manual: true)
  }

  private func speak(working: Bool, manual: Bool = false) {
    guard decrees || manual else { return }
    stage.decree = stage.mood.decree(working: working, previous: stage.decree)
    stage.decreeUntil = stage.clock + 3.5
    nextSpeech = stage.clock + .random(in: 90...150)
  }

  private func landing() -> CGPoint? {
    let pointer = NSEvent.mouseLocation
    for screen in NSScreen.screens.shuffled() {
      let box = screen.visibleFrame.insetBy(dx: 110, dy: 80)
      guard box.width > 0, box.height > 60 else { continue }
      for _ in 0..<12 {
        let x = Double.random(in: box.minX...box.maxX)
        let y = Double.random(in: box.minY...(box.maxY - 55))
        if hypot(x - pointer.x, y + 40 - pointer.y) > 165 { return CGPoint(x: x, y: y) }
      }
    }
    return nil
  }

  private func travel(_ dt: Double, _ distance: Double) {
    let now = Supervisor.now

    if now >= nextMood {
      nextMood = now + 1000
      personality.update(now: now / 1000, hour: Calendar.current.component(.hour, from: Date()),
        jobs: herdrVisible ? supervisor.jobs : [])
      stage.mood = personality.mood
    }
    if let visit = supervisor.visit, !visit.judgment {
      stage.clock += dt
      guard supervisor.aim != nil else {
        remote = false
        stage.presence = min(1, stage.presence + dt / 0.55)
        return
      }
      stage.presence = max(0, min(1, (visit.start - now - 100) / 550))
      remote = stage.presence == 0
      return
    }
    if remote || (!arriving && stage.presence < 1 && destination == nil && popStart == nil) {
      remote = false
      stage.presence = 0
      arriving = true
    }
    let due = supervise ? supervisor.queue.next(now) : nil
    if arriving {
      stage.clock += dt
      stage.presence = min(1, stage.presence + dt / 0.55)
      arriving = stage.presence < 1
      return
    }
    if let popStart {
      let t = ProcessInfo.processInfo.systemUptime - popStart
      stage.clock += dt
      if t >= Self.popEnd
        || (destination != nil
          && !NSScreen.screens.contains(where: { $0.frame.contains(destination!) }))
      {
        finishPop()
      } else {
        if t >= Self.fade && t < Self.returnAt && destination == nil { destination = landing() }
        if t >= Self.returnAt { destination = nil }
        stage.presence = Self.popPresence(t)
      }
      return
    }
    if !manualJump, stage.clock >= stage.summonUntil, stage.clock >= stage.decreeUntil,
      let due, herdrVisible {
      supervisor.send(due, now: now, bots: stage.bots)
      return
    }
    jumpDelay -= dt
    if manualJump || (randomJumps && jumpDelay <= 0 && stage.power == .idle && stage.clock >= stage.decreeUntil) {
      manualJump = false
      jumpDelay = .random(in: 60...180)
      popStart = ProcessInfo.processInfo.systemUptime
      return
    }
    if decrees && stage.clock >= nextSpeech && stage.power == .idle {
      speak(working: herdrVisible && !supervisor.jobs.isEmpty)
    }
    advance(dt, distance)
  }
  private static let fade = 0.35
  private static let dwell = 3.0
  private static let returnAt = 3 * fade + dwell
  private static let popEnd = returnAt + fade

  static func popPresence(_ t: Double) -> Double {
    if t >= popEnd || (2 * fade...2 * fade + dwell).contains(t) { return 1 }
    return min(1, abs(t - fade) / fade, abs(t - returnAt) / fade)
  }

  private func finishPop() {
    guard popStart != nil else { return }
    popStart = nil
    destination = nil
    stage.presence = 1
  }

  private func advance(_ dt: Double, _ distance: Double) {
    stage.clock += dt
    stage.time += dt
    if stage.power == .idle {
      cooldown -= dt
      if cooldown <= 0 {
        start(Power.choose(last: lastPower, mood: stage.mood))
        return
      }
    } else if stage.time >= duration {
      start(.idle)
      return
    } else {
      stage.strength = ease(min(stage.time, duration - stage.time) / 0.75)
    }

    // Ease through each end of the Dock and settle gently before a spell.
    let target = stage.power == .idle ? 1.0 : 0.0
    stage.hover += min(dt / 0.75, max(-dt / 0.75, target - stage.hover))
    if distance > 0 {
      routePhase += dt * 64 * stage.mood.speed / max(320, distance) * ease(stage.hover)
    }
    stage.drift = sin(routePhase) * stage.hover
    stage.gesture = stage.hover * max(0, sin(stage.clock * 0.45))
  }

  private func start(_ power: Power) {
    stage.power = power
    stage.time = 0
    stage.strength = 0
    duration = power.duration
    if power == .idle { cooldown = .random(in: 45...90) } else { lastPower = power }
  }

  @objc private func toggleVisibility() {
    hidden.toggle()
    visibilityItem?.title = hidden ? "Show Doomnyan" : "Hide Doomnyan"
    if hidden {
      recall()
      panel?.orderOut(nil)
      timer?.invalidate()
      timer = nil
    } else {
      nextLayout = 0
      startTimer()
    }
  }

  @objc private func togglePause() {
    paused.toggle()
    if paused {
      recall()
      stage.presence = 1
      arriving = false
    }
    pauseItem?.title = paused ? "Resume Doomnyan" : "Pause Doomnyan"
  }

  private func show(_ power: Power) {
    if paused { togglePause() }
    recall()
    start(power)
    if hidden { toggleVisibility() }
  }

  @objc private func performPower(_ sender: NSMenuItem) { show(Power.allCases[sender.tag]) }
  @objc private func quit() {
    NSApp.terminate(nil)
  }
}

MainActor.assumeIsolated {
  if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--preview" {
    do {
      try MochiApp().preview(Stage(resources: .main)!,
        directory: URL(fileURLWithPath: CommandLine.arguments[2]))
      exit(0)
    } catch { print(error); exit(1) }
  }
  if CommandLine.arguments.contains("--verify") {
    MochiApp().verify(Stage(resources: .main)!)
    exit(0)
  }
  let app = NSApplication.shared
  let delegate = MochiApp()
  app.setActivationPolicy(.accessory)
  app.delegate = delegate
  withExtendedLifetime(delegate) { app.run() }
}
