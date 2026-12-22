import AppKit
import ImageIO

struct Walkway {
  let horizontal: ClosedRange<CGFloat>
  let floor: CGFloat

  static func current(petWidth: CGFloat) -> Walkway? {
    guard let primary = NSScreen.screens.first else { return nil }
    let orientation = UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation")
    if orientation != "left", orientation != "right",
      let dock = visibleDock(primaryTop: primary.frame.maxY, petWidth: petWidth)
    {
      let padding = petWidth * 0.47
      return Walkway(
        horizontal: (dock.minX + padding)...(dock.maxX - padding),
        floor: dock.maxY - 1)
    }

    // A hidden or side-mounted Dock leaves the bottom of the usable screen available.
    let visible = primary.visibleFrame
    let halfSpan = max(0, min(360, visible.width * 0.29, (visible.width - petWidth) / 2))
    return Walkway(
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
  private var walkway: Walkway?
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

  private var remote = false
  private var arriving = false
  private var paused = false
  private var hidden = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard let stage = Stage(resources: .main) else {
      let alert = NSAlert()
      alert.messageText = "Dr. Doomnyan couldn’t load"
      alert.informativeText = "The app’s sprite sheet is missing or damaged."
      alert.runModal()
      NSApp.terminate(nil)
      return
    }
    self.stage = stage
    let defaults = UserDefaults.standard
    defaults.register(defaults: ["AI Supervisor": false, "Random Teleportation": true,
      "Royal Decrees": true, "Doombots": true])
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
        systemSymbolName: "pawprint.fill", accessibilityDescription: "Dr. Doomnyan")
      button.toolTip = "Dr. Doomnyan"
      button.setAccessibilityLabel("Dr. Doomnyan")
    }
    let menu = NSMenu()
    visibilityItem = addItem("Hide Doomnyan", action: #selector(toggleVisibility), to: menu)
    pauseItem = addItem("Pause Doomnyan", action: #selector(togglePause), to: menu)
    for (key, enabled) in [("AI Supervisor", supervise), ("Random Teleportation", randomJumps),
      ("Royal Decrees", decrees), ("Doombots", stage.bots)] {
      addItem(key, action: #selector(option(_:)), to: menu).state = enabled ? .on : .off
    }
    let powers = NSMenu(title: "Doom Powers")
    for (index, power) in Power.allCases.enumerated() {
      addItem(power.rawValue, action: #selector(performPower(_:)), to: powers).tag = index
    }
    addItem("Teleport", action: #selector(teleport), to: powers)
    addItem("Summon Doombots", action: #selector(summon), to: powers)
    addItem("Issue Royal Decree", action: #selector(proclaim), to: powers)
    let root = menu.addItem(withTitle: powers.title, action: nil, keyEquivalent: "")
    root.submenu = powers
    menu.addItem(.separator())
    addItem("Quit Dr. Doomnyan", action: #selector(quit), to: menu, key: "q")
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
    panel.title = "Dr. Doomnyan"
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

    if now >= nextLayout {
      walkway = Walkway.current(petWidth: petSize.width)
      nextLayout = now + 0.2
    }
    guard let walkway else {
      hideScouts()
      panel.orderOut(nil)
      return
    }

    let distance = walkway.horizontal.upperBound - walkway.horizontal.lowerBound
    let pointer = NSEvent.mouseLocation
    let nearby = panel.frame.insetBy(dx: -24, dy: -24).contains(pointer)
    let opacity: CGFloat = nearby ? 0.18 : 1
    if abs(panel.alphaValue - opacity) > 0.001 {
      panel.alphaValue += (opacity - panel.alphaValue) * min(1, delta * 14)
    }
    if !paused {
      travel(delta, distance)
      stage.needsDisplay = true
    }
    let center = walkway.horizontal.lowerBound + progress * distance
    let previous = floorY ?? walkway.floor
    let floor = previous + (walkway.floor - previous) * (1 - exp(-delta * 18))
    floorY = floor
    var x = destination?.x ?? CGFloat(center)
    var y = destination?.y ?? CGFloat(floor)
    stage.cast = nil
    if remote {
      guard let visit = supervisor.visit, let point = supervisor.aim,
        let screen = NSScreen.screens.first,
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "dev.herdr.app"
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

  private func connect() {
    do { try supervisor.setup() } catch {
      NSLog("Mochi Herdr setup: %@", error.localizedDescription)
    }
  }

  @objc private func option(_ sender: NSMenuItem) {
    let enabled = sender.state != .on
    sender.state = enabled ? .on : .off
    UserDefaults.standard.set(enabled, forKey: sender.title)
    if sender.title == "AI Supervisor" {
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

  private func recall() {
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
    speak(working: supervise && !supervisor.jobs.isEmpty, manual: true)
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
    if supervise { supervisor.poll(now) }
    if now >= nextMood {
      nextMood = now + 1000
      personality.update(now: now / 1000, hour: Calendar.current.component(.hour, from: Date()),
        jobs: supervise ? supervisor.jobs : [])
      stage.mood = personality.mood
    }
    if let visit = supervisor.visit {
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
      let due, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "dev.herdr.app" {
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
      speak(working: supervise && !supervisor.jobs.isEmpty)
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
