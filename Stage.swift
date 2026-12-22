import AppKit
import ImageIO

enum Power: String, CaseIterable {
  case idle = "Royal Idle"
  case mystic = "Mystic Arts"
  case bolt = "Doom Lightning"
  case throne = "Latverian Throne"
  case float = "Levitation"
  case shield = "Protective Shield"
  case play = "Curious Cat"
  case cool = "Too Hot"
  case nap = "Royal Nap"

  var duration: Double {
    switch self {
    case .idle: return .infinity
    case .mystic: return .random(in: 6...9)
    case .bolt, .shield: return .random(in: 4...6)
    case .throne: return .random(in: 20...40)
    case .nap: return .random(in: 30...60)
    case .float: return .random(in: 5...8)
    case .play: return .random(in: 5...7)
    case .cool: return 6
    }
  }

  static func choose(last: Power?, mood: Mood) -> Power {
    var pool = mood.powers
    if Int.random(in: 0..<100) < 15 { pool = [.play, .cool] }
    return pool.filter { $0 != last }.randomElement()!
  }
}

func ease(_ x: Double) -> Double {
  let u = min(1, max(0, x))
  return u * u * (3 - 2 * u)
}

// Coordinates in points, with the origin at the centre of the floor and y increasing down.
final class Stage: NSView {
  static let canvas = NSSize(width: 192, height: 132)
  var clicked = false
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) { clicked = true }

  var power = Power.idle
  var time = 0.0, clock = 0.0, strength = 0.0, gesture = 0.0
  var hover = 0.0, drift = 0.0
  var cast: (style: Int, time: Double, matched: Bool)?
  var offset = 0.0, presence = 1.0
  var mood = Mood.royal
  var bots = true
  var awayBots = 0
  var summonUntil = 0.0
  var decree: String?
  var decreeUntil = 0.0
  private var inspecting = 0.0
  private var parts = [String: CGImage]()
  private let green = NSColor(srgbRed: 0.14, green: 1, blue: 0.57, alpha: 1).cgColor
  private let ice = NSColor(srgbRed: 0.85, green: 1, blue: 0.79, alpha: 1).cgColor

  init?(resources: Bundle) {
    super.init(frame: NSRect(origin: .zero, size: Self.canvas))
    for name in ["Mochi", "Royal"] {
      guard let url = resources.url(forResource: name, withExtension: "png"),
        let src = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
        image.width == 1254, image.height == 1254
      else { return nil }
      parts[name] = image
    }
    // Cut articulated pieces once, keeping original alpha along the outside contour.
    func cut(_ key: String, _ rect: CGRect, _ outline: [Int] = [], royal: Bool = false) {
      let c = CGContext(
        data: nil, width: Int(rect.width), height: Int(rect.height), bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      c.translateBy(x: -rect.minX, y: rect.maxY)
      c.scaleBy(x: 1, y: -1)
      if !outline.isEmpty {
        c.addLines(
          between: Swift.stride(from: 0, to: outline.count, by: 2).map {
            CGPoint(x: outline[$0], y: outline[$0 + 1])
          })
        c.closePath()
        c.clip()
      }
      c.translateBy(x: 0, y: 1254)
      c.scaleBy(x: 1, y: -1)
      c.draw(parts[royal ? "Royal" : "Mochi"]!, in: CGRect(x: 0, y: 0, width: 1254, height: 1254))
      parts[key] = c.makeImage()
    }
    cut("chair", CGRect(x: 85, y: 5, width: 450, height: 580), royal: true)
    cut(
      "body", CGRect(x: 720, y: 283, width: 440, height: 300),
      [810, 310, 875, 300, 942, 311, 1010, 300, 1070, 310, 1160, 580, 720, 580], royal: true)
    cut(
      "head", CGRect(x: 76, y: 10, width: 296, height: 220),
      [76, 10, 372, 10, 372, 221, 284, 226, 219, 229, 125, 225, 76, 220])
    cut(
      "arm", CGRect(x: 390, y: 810, width: 150, height: 125),
      [
        398, 893, 417, 868, 448, 852, 470, 849, 480, 825, 505, 814, 526, 825, 534, 847, 522, 874,
        484, 905, 433, 932, 409, 925,
      ], royal: true)
    cut(
      "rest", CGRect(x: 676, y: 956, width: 550, height: 277),
      [820, 963, 930, 960, 1096, 956, 1230, 1232, 676, 1232], royal: true)
    cut(
      "chin", CGRect(x: 826, y: 917, width: 94, height: 155),
      [
        828, 1046, 851, 979, 844, 944, 849, 928, 868, 921, 889, 926, 914, 962, 912, 1005, 900, 1053,
        869, 1070,
      ], royal: true)
    cut(
      "bare", CGRect(x: 467, y: 832, width: 308, height: 224),
      [467, 832, 775, 832, 775, 1046, 711, 1029, 661, 1049, 600, 1049, 539, 1029, 467, 1046])
    cut(
      "mask", CGRect(x: 1068, y: 1071, width: 142, height: 155),
      [
        1069, 1137, 1109, 1075, 1159, 1073, 1150, 1098, 1180, 1123, 1196, 1117, 1205, 1176, 1188,
        1218, 1160, 1226, 1086, 1191,
      ])
  }
  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ dirtyRect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    c.clear(bounds)
    c.saveGState()
    c.translateBy(x: bounds.midX + offset, y: 6)
    c.scaleBy(x: 1, y: -1)
    if let cast {
      c.scaleBy(x: -1, y: 1)
      renderCast(c, style: cast.style, t: cast.time, matched: cast.matched)
    } else {
      materialize(c, amount: presence)
      if clock < summonUntil {
        companions(c, amount: ease(min(summonUntil - clock, clock - summonUntil + 6) / 0.5) * presence)
      }
    }
    c.restoreGState()
    if let decree, clock < decreeUntil, cast != nil || presence == 1 {
      speech(decree, alpha: ease(min(decreeUntil - clock, clock - decreeUntil + 3.5) / 0.25))
    }
  }

  private func companions(_ c: CGContext, amount: Double, away: Int = 0) {
    for side in [-1.0, 1.0].dropLast(away) {
      c.saveGState()
      c.translateBy(x: side * 55, y: -55 + 9 * sin(clock * 2 + side))
      drawBot(c, time: clock, side: side, scale: amount * 0.85)
      c.restoreGState()
    }
  }

  private func speech(_ text: String, alpha: Double) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    c.saveGState()
    defer { c.restoreGState() }
    c.setAlpha(alpha)
    let line = NSAttributedString(string: text, attributes: [
      .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
      .foregroundColor: NSColor.white
    ])
    let size = line.size()
    let box = NSRect(x: bounds.midX - size.width / 2 - 10, y: 105, width: size.width + 20, height: 24)
    let bubble = NSBezierPath(roundedRect: box, xRadius: 11, yRadius: 11)
    NSColor(srgbRed: 0.04, green: 0.12, blue: 0.12, alpha: 0.95).setFill()
    bubble.fill()
    NSColor(srgbRed: 0.35, green: 0.94, blue: 0.72, alpha: 0.85).setStroke()
    bubble.stroke()
    let tail = NSBezierPath()
    tail.move(to: CGPoint(x: 88, y: 106))
    tail.line(to: CGPoint(x: 96, y: 99))
    tail.line(to: CGPoint(x: 100, y: 106))
    tail.fill()
    line.draw(at: CGPoint(x: box.minX + 10, y: box.midY - size.height / 2))
  }

  func render(_ c: CGContext) {
    c.saveGState()
    defer { c.restoreGState() }
    c.interpolationQuality = .high
    func part(
      _ name: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ angle: Double = 0,
      _ alpha: Double = 1
    ) {
      guard alpha > 0 else { return }
      c.saveGState()
      c.setAlpha(alpha)
      c.translateBy(x: x, y: y)
      c.rotate(by: angle)
      c.scaleBy(x: w < 0 ? -1 : 1, y: -1)
      c.draw(parts[name]!, in: CGRect(x: -abs(w) / 2, y: -h / 2, width: abs(w), height: h))
      c.restoreGState()
    }
    let t = time
    let a = strength
    let p = power
    let sit = (p == .throne || p == .nap) ? a : 0
    let sleep = p == .nap ? a * ease((t - 1) / 2) : 0
    let fly = p == .float ? a : 0
    let cool = p == .cool ? ease((min(t, 6 - t) - 0.38) / 0.7) * a : 0
    let breath = sin(clock * 2.25 * mood.speed)
    let lift = fly * (14 + 2.3 * sin(t * 3)) + hover * (8 + 1.6 * sin(clock * 2.5))
    let sway = 0.75 * sin(clock * 1.6) + drift * 1.4
    let chest = -24 - lift - 0.58 * breath - 4 * sit
    let play = p == .play ? a : 0
    let hit = ease((t - 3.1) / 0.17)
    let bat = play * (hit - ease((t - 3.3) / 0.55))
    let turn = gesture * sin(clock * 2) * 0.11 + play * (0.17 * sin(t * 3) - 0.24 * bat)
    let headX = sway + turn * 9 - 2 * sit + drift + 5 * inspecting
    let headY = chest - 23 - 0.46 * sin(clock * 2.25 - 0.45) + 2 * sleep + bat * 2
    let tilt =
      turn - 0.12 * sit - 0.09 * sleep + 0.025 * sin(clock * 1.35) + 0.055 * drift
      + 0.28 * inspecting + (mood == .curious ? 0.10 * sin(clock * 2) : 0)
    if p == .throne && sit > 0 {
      c.saveGState()
      c.translateBy(x: 0, y: -65 * sit)
      c.rotate(by: t * 0.19)
      c.setAlpha(sit)
      c.setShadow(offset: .zero, blur: 4, color: green)
      Magic.draw(Magic.sunburst, in: c, width: 126 * sit, height: 126 * sit)
      c.restoreGState()
    }
    if sit > 0 { part("chair", 0, -48 * sit, 78, 96 * sit, 0, sit) }
    if fly + hover > 0 {
      c.setFillColor(NSColor.black.withAlphaComponent(0.24 * (fly + hover)).cgColor)
      c.fillEllipse(in: CGRect(x: -19, y: -3, width: 38, height: 4))
    }
    if fly > 0 {
      c.saveGState()
      c.translateBy(x: 0, y: -4)
      c.scaleBy(x: fly, y: 0.23 * fly)
      c.setAlpha(fly)
      c.setShadow(offset: .zero, blur: 4, color: green)
      Magic.seal(c, radius: 36, angle: t * 1.6)
      c.restoreGState()
    }
    // Separate lower cape panels move out of phase with the shoulders.
    for side in [-1.0, 1.0] {
      c.saveGState()
      c.translateBy(x: side * 13, y: chest - 4)
      c.rotate(
        by: side * (-0.055 - 0.38 * fly) + 0.04 * sin(clock * 3 + side) + 0.13 * fly
          * sin(t * 6 + side) + 0.25 * drift + 0.06 * hover * sin(clock * 5 + side))
      c.clip(to: CGRect(x: side < 0 ? -24 : 2, y: 0, width: 22, height: 26))
      part("body", -side * 13, 9, 56, 37)
      c.restoreGState()
    }
    part("body", 0, chest + 5, 54, 37 + breath, 0, 1 - sit)
    part("rest", 0, chest + 10, 59, 30, 0, sit)
    c.saveGState()
    c.translateBy(x: headX, y: headY)
    c.rotate(by: tilt)
    part("head", 0, 0, 49, 36, 0, cool < 0.23 ? 1 : 0)
    part("bare", 0, 0, 50, 36, 0, cool >= 0.23 ? 1 : 0)
    let blinkTime = mood == .sleepy ? 0.65 : 0.115
    let blink = max(sleep, 1 - ease(abs(clock.truncatingRemainder(dividingBy: 4.37) - 2) / blinkTime))
    if blink > 0 && cool == 0 {
      for x in [-7.1, 8.1] {
        c.setFillColor(NSColor(srgbRed: 0.58, green: 0.45, blue: 0.33, alpha: 1).cgColor)
        c.fillEllipse(in: CGRect(x: x - 4.4, y: 0.8, width: 8.8, height: 6.4 * blink))
        c.setStrokeColor(NSColor.black.cgColor)
        c.setLineWidth(0.85)
        c.move(to: CGPoint(x: x - 4, y: 1 + 4 * blink))
        c.addQuadCurve(
          to: CGPoint(x: x + 4, y: 1 + 4 * blink), control: CGPoint(x: x, y: 2 + 7 * blink))
        c.strokePath()
      }
    }
    c.restoreGState()
    if cool > 0 {
      part(
        "mask", headX + 18 * cool * cool, headY + 6 + 26 * cool, 31 - 7 * cool, 25,
        -0.5 + 0.6 * cool, ease((cool - 0.15) * 10))
    }
    for side in [-1.0, 1.0] {
      let cast = (p == .mystic && side > 0) || p == .shield
      var angle =
        1.90 + 0.055 * sin(clock * 2 + side) - hover * (0.45 + 0.09 * sin(clock * 2.5 + side))
      if cast { angle -= a * (1.91 + 0.18 * sin(t * 4 + side)) }
      angle -= fly * (1.95 + 0.16 * sin(t * 3))
      if p == .bolt { angle += a * (0.96 + 0.16 * sin(t * 5)) }
      if side > 0 { angle -= play * (1.62 + 0.35 * sin(3 * t)) + bat * 0.83 }
      if p == .cool { angle -= a * (side < 0 ? 2.48 + 0.25 * sin(t * 7) : 2.45 - 1.16 * cool) }
      let x = side * 12 + sway * 0.4
      let y = chest - 1
      let length = 8 + 3 * a + bat * 4
      part(
        "arm", x + side * length * cos(angle) / 2, y + length * sin(angle) / 2, side * (15 + 3 * a),
        15, side * (angle + 0.52), 1 - sit)
      if side > 0 && p == .mystic {
        circle(c, x + length * cos(angle) + 7, y + length * sin(angle) - 5, a, t)
      }
    }
    part("chin", headX - 6, headY + 22, 10, 17, tilt, sit)
    effects(c, chest, headX, a, t)
  }

  private func circle(_ c: CGContext, _ x: Double, _ y: Double, _ a: Double, _ t: Double) {
    guard a > 0 else { return }
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: x, y: y)
    c.scaleBy(x: a, y: a)
    c.setShadow(offset: .zero, blur: 3, color: green)
    Magic.seal(c, radius: 19, angle: t)
    Magic.orb(c, radius: 9, time: t)
  }

  private func effects(_ c: CGContext, _ y: Double, _ x: Double, _ a: Double, _ t: Double) {
    c.saveGState()
    defer { c.restoreGState() }
    c.setShadow(offset: .zero, blur: 5, color: green)
    c.setFillColor(ice)
    c.setStrokeColor(green)
    c.setAlpha(a)
    switch power {
    case .bolt:
      guard a > 0 else { return }
      c.translateBy(x: x, y: y + 4)
      let span = (98 + 13 * sin(t * 12)) * a
      Magic.draw(Magic.storm.frame(t), in: c, width: span, height: span * 0.76)
      Magic.orb(c, radius: 9 * a, time: t)
      c.translateBy(x: -x, y: -y - 4)
    case .shield:
      guard a > 0 else { return }
      let diameter = (84 + 2 * sin(4 * t)) * a
      c.saveGState()
      c.translateBy(x: 0, y: -33)
      c.setAlpha(a * 0.46)
      Magic.draw(Magic.ward.frame(t), in: c, width: diameter, height: diameter)
      c.setAlpha(a)
      c.setStrokeColor(ice)
      for i in 0..<3 {
        let angle = t * 1.7 + Double(i) * 2 * .pi / 3
        c.addArc(center: .zero, radius: diameter * 0.45, startAngle: angle,
          endAngle: angle + 0.73, clockwise: false)
        c.strokePath()
      }
      c.restoreGState()
    case .float:
      guard a > 0 else { return }
      c.saveGState()
      c.translateBy(x: x, y: -17 - 2 * sin(t * 3))
      Magic.draw(Magic.lift.frame(t), in: c, width: 78 * a, height: 48 * a)
      c.restoreGState()
    case .throne:
      guard a > 0 else { return }
      for side in [-1.0, 1.0] {
        c.saveGState()
        c.translateBy(x: side * 43 * a, y: (-50 + 6 * sin(t * 2 + side)) * a)
        c.rotate(by: side * 0.14 * sin(t * 2))
        Magic.draw(Magic.emerald, in: c, width: 17 * a, height: 31 * a)
        c.restoreGState()
      }
    case .play:
      let flight = max(0, t - 3.22)
      let px = 31 + 6 * cos(t * 3) + flight * 43
      let py = y - 14 + 5 * sin(t * 2.5) - flight * 57 + flight * flight * 25
      c.setAlpha(a * (1 - ease(flight)))
      c.setFillColor(green)
      c.fillEllipse(in: CGRect(x: px - 4, y: py - 4, width: 8, height: 8))
      c.setFillColor(ice)
      c.fillEllipse(in: CGRect(x: px - 2, y: py - 3, width: 3, height: 3))
    case .nap:
      for i in 0...2 {
        let u = (t / 4 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
        let px = x + 19 + u * 9
        let py = -65 - u * 24
        c.setAlpha(a * sin(.pi * u))
        c.setStrokeColor(ice)
        c.addLines(between: [
          CGPoint(x: px, y: py), CGPoint(x: px + 4, y: py), CGPoint(x: px, y: py + 5),
          CGPoint(x: px + 4, y: py + 5),
        ])
        c.strokePath()
      }
    default: break
    }
    let intensity =
      power == .idle ? gesture : ([.float, .bolt, .mystic, .shield].contains(power) ? a : 0)
    guard intensity > 0 else { return }
    for i in 0..<(power == .idle ? 3 : 14) {
      let k = Double(i)
      let u = (clock * 0.52 + k * 0.618).truncatingRemainder(dividingBy: 1)
      let px = (i % 2 == 0 ? 1.0 : -1.0) * (24 + 6 * sin(k + u * 4))
      c.setAlpha(intensity * sin(.pi * u))
      c.fillEllipse(in: CGRect(x: px, y: y + 14 - u * 56, width: 1.5, height: 1.5))
    }
  }
}

extension Stage {
  // A horizontal opening hides the body progressively as Doomnyan drops through it.
  func materialize(_ c: CGContext, amount: Double) {
    guard amount > 0 else { return }
    c.saveGState()
    defer { c.restoreGState() }
    if amount < 1 {
      let r = 39 * min(1, amount * 5, (1 - amount) * 5)
      c.saveGState()
      c.translateBy(x: 0, y: -3)
      c.scaleBy(x: 1, y: 0.23)
      c.setShadow(offset: .zero, blur: 8, color: green)
      c.setFillColor(NSColor(srgbRed: 0.01, green: 0.08, blue: 0.08, alpha: 0.96).cgColor)
      c.fillEllipse(in: CGRect(x: -r, y: -r, width: 2*r, height: 2*r))
      circle(c, 0, 0, r / 15, -clock * 4)
      circle(c, 0, 0, r / 18, clock * 3)
      c.restoreGState()
      for side in [-1.0, 1.0] {
        c.setStrokeColor(ice)
        c.setLineWidth(1.2)
        c.setShadow(offset: .zero, blur: 4, color: green)
        for i in 0...18 {
          let u = Double(i) / 18
          let x = side * r * (1 + 0.16 * sin(u * 21 + clock * 16)) * sqrt(1 - u*u)
          let point = CGPoint(x: x, y: -3 - 2.3 * r * u)
          if i == 0 { c.move(to: point) } else { c.addLine(to: point) }
        }
        c.strokePath()
      }
      c.setShadow(offset: .zero, blur: 0, color: nil)
      c.setFillColor(green)
      for i in 0..<18 {
        let k = Double(i)
        let u = (clock * 1.4 + k * 0.61).truncatingRemainder(dividingBy: 1)
        c.fillEllipse(in: CGRect(x: r * cos(k * 4 + clock), y: -4 - u * r * 2, width: 2, height: 2))
      }
      c.clip(to: CGRect(x: -96, y: -126, width: 192, height: 124))
      c.translateBy(x: 0, y: 92 * (1 - ease(amount)))
    }
    render(c)
  }

  func renderCast(_ c: CGContext, style: Int, t: Double, matched: Bool) {
    let saved = (power, time, strength, gesture, hover, drift)
    defer { (power, time, strength, gesture, hover, drift) = saved }
    time = t
    power = style == 3 ? .float : .mystic
    hover = 0
    drift = 0
    strength = ease(min(t - 0.45, 4.1 - t) / 0.7)
    gesture = style == 2 ? sin(t * 12) : 0
    inspecting = ease((t - 0.35) / 0.35) * ease((1.6 - t) / 0.4)
    defer { inspecting = 0 }
    if bots { companions(c, amount: ease(min(t - 0.45, 4.25 - t) / 0.5), away: awayBots) }
    let nod = 4 * sin(.pi * ease((t - 3.5) / 0.55))
    c.saveGState()
    c.translateBy(x: 0, y: nod)
    materialize(c, amount: max(0, min(1, t / 0.48, (4.75 - t) / 0.48)))
    c.restoreGState()
    guard (0.5...4.2).contains(t) else { return }
    let fire: Bool
    switch style {
    case 0: fire = (1.3...3.3).contains(t) && (t - 1.3).truncatingRemainder(dividingBy: 0.7) < 0.34
    case 1: fire = (1.6...3.2).contains(t)
    case 2: fire = (2.5...3.2).contains(t)
    default: fire = (1.25...3.4).contains(t) && t.truncatingRemainder(dividingBy: 0.28) < 0.22
    }
    c.setShadow(offset: .zero, blur: 4, color: green)
    c.setStrokeColor(green)
    c.setLineWidth(fire ? 2 : 1)
    let r = (matched ? 6.0 : 9.0) + sin(9 * t)
    c.addArc(
      center: CGPoint(x: 80, y: -6), radius: r, startAngle: t * 5, endAngle: t * 5 + 5.5,
      clockwise: false)
    c.strokePath()
    guard fire else { return }
    let path = CGMutablePath()
    let startY = style == 3 ? -43.0 : -30
    path.move(to: CGPoint(x: 29, y: startY))
    for j in 1...12 {
      let u = Double(j) / 12
      let noise = style == 1 ? 0 : sin(u * 65 + t * 78) * (style >= 2 ? 9 : 5) * sin(.pi * u)
      path.addLine(to: CGPoint(x: 29 + 51 * u, y: startY + (-6 - startY) * u + noise))
    }
    for width in [style == 2 ? 7.0 : 4.0, 1.5] {
      c.setStrokeColor(width > 2 ? green : ice)
      c.setLineWidth(width)
      c.addPath(path)
      c.strokePath()
    }
  }
}

private enum Magic {
  static func image(_ name: String) -> CGImage? {
    guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Ultimate"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  struct Loop {
    let frames: [CGImage]
    let fps: Double

    init(_ name: String, count: Int, fps: Double) {
      frames = (0..<count).compactMap { Magic.image(name + String(format: "%02d", $0)) }
      self.fps = fps
    }

    func frame(_ time: Double) -> CGImage? {
      frames.isEmpty ? nil : frames[Int(abs(time) * fps) % frames.count]
    }
  }

  static let storm = Loop("storm", count: 16, fps: 14)
  static let lift = Loop("lift", count: 24, fps: 16)
  static let ward = Loop("ward", count: 24, fps: 12)
  static let sunburst = image("sunburst")
  static let emerald = image("emerald")

  static func draw(_ image: CGImage?, in c: CGContext, width: Double, height: Double) {
    guard let image else { return }
    c.saveGState()
    c.scaleBy(x: 1, y: -1)
    c.draw(image, in: CGRect(x: -width/2, y: -height/2, width: width, height: height))
    c.restoreGState()
  }

  static let sigil = image("seal")
  static let plasma = (0..<24).compactMap { image(String(format: "orb%02d", $0)) }

  static func seal(_ c: CGContext, radius: Double, angle: Double) {
    guard let sigil else { return }
    c.saveGState()
    c.rotate(by: angle)
    c.draw(sigil, in: CGRect(x: -radius, y: -radius, width: 2*radius, height: 2*radius))
    c.restoreGState()
  }

  static func orb(_ c: CGContext, radius: Double, time: Double) {
    guard !plasma.isEmpty else { return }
    let frame = plasma[Int(abs(time)*24) % plasma.count]
    c.draw(frame, in: CGRect(x: -radius, y: -radius, width: 2*radius, height: 2*radius))
  }
}

// A separate click-through panel lets the spell reach beyond the patrol sprite.
final class JudgmentView: NSView {
  var elapsed = 0.0
  var zap = false
  var feet = CGPoint.zero
  var target = CGPoint.zero
  private let frames = (0..<63).compactMap { Magic.image(String(format: "%02d", $0)) }
  var ready: Bool { frames.count == 63 && Magic.sigil != nil && Magic.plasma.count == 24 }
  private var releasedAt: Double?

  func begin(zap: Bool) {
    self.zap = zap
    releasedAt = nil
  }

  func finished(after seconds: Double, buttonDown: Bool) -> Bool {
    elapsed = seconds
    guard zap else { return elapsed >= 5.2 }
    // A tap must still have time to reach the cursor before it fades.
    if !buttonDown && releasedAt == nil { releasedAt = max(0.26, seconds) }
    guard let releasedAt else { return false }
    return elapsed >= releasedAt + 0.28
  }

  private var poseTime: Double {
    guard zap else { return elapsed }
    if elapsed < 0.16 { return elapsed * 2.5 / 0.16 }
    if let releasedAt, elapsed >= releasedAt {
      return 4 + (elapsed-releasedAt) * 1.2 / 0.28
    }
    // Play the initial strike once, then cycle frames 31...45. The cape
    // completes two waves in these 15 frames, before the beam fades.
    let hold = elapsed - 0.16
    let strike = 1.0 / 12
    if hold < strike { return 2.5 + hold }
    return 2.5 + strike + (hold - strike).truncatingRemainder(dividingBy: 15.0 / 12)
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    c.clear(bounds)
    render(c)
  }

  func render(_ c: CGContext) {
    guard ready else { return }
    c.saveGState()
    defer { c.restoreGState() }
    let t = poseTime
    let charge = ease(t / 2.5)
    let fire = ease((t - 2.3) / 0.2) * (1 - ease((t - 4) / 0.35))
    let intensity = ease(t / 0.7) * (1 - ease((t - 4) / 0.35))
    let scale = 1 + (zap ? 0.1 : 0.65) * intensity
    let side = target.x < feet.x ? -1.0 : 1.0
    // Keep the paws and eyes moving with the recoil while the tip stays pinned.
    let recoil = zap ? fire * (1 - cos(elapsed * 16)) * 1.2 : 0
    c.translateBy(x: feet.x - side * recoil, y: feet.y)
    c.scaleBy(x: side * scale, y: scale)
    let mint = NSColor(srgbRed: 0.09, green: 1, blue: 0.52, alpha: 1).cgColor
    let gold = NSColor(srgbRed: 1, green: 0.75, blue: 0.16, alpha: 1).cgColor
    let red = NSColor.systemRed.cgColor
    let white = NSColor.white.cgColor
    func dot(_ x: Double, _ y: Double, _ radius: Double, _ color: CGColor) {
      c.setFillColor(color)
      c.fillEllipse(in: CGRect(x: x-radius, y: y-radius, width: radius*2, height: radius*2))
    }
    if !zap {
      c.saveGState()
      c.translateBy(x: 0, y: 37)
      c.setAlpha(intensity)
      c.setShadow(offset: .zero, blur: 5, color: mint)
      Magic.seal(c, radius: 36+10*charge, angle: t*0.8)
      c.translateBy(x: 0, y: -35)
      c.scaleBy(x: 1, y: 0.17)
      Magic.seal(c, radius: 49, angle: -t*2)
      c.restoreGState()
    }
    c.draw(frames[min(62,Int(t*12))], in: CGRect(x: -40, y: -3, width: 80, height: 80))
    if t > 4.35 {
      let u = (t-4.35)/0.85
      c.setAlpha(sin(.pi*u)*0.8)
      for i in 0...3 { dot(14+u*17+Double(i)*3, 39+u*12+sin(Double(i))*3, 2+u*3, white) }
      return
    }
    c.setAlpha(intensity)
    c.setShadow(offset: .zero, blur: 5, color: red)
    for x in [-7.0,7.0] {
      c.saveGState()
      c.translateBy(x: x+2*fire, y: 42.5-2.4*intensity+1.3*fire)
      c.rotate(by: x > 0 ? 0.3 : -0.3)
      c.scaleBy(x: 1, y: 0.45)
      dot(0, 0, 3.1, red)
      dot(0, 0, 1.4, white)
      c.restoreGState()
    }
    let x = 15.2*fire, y = 21+5*fire
    c.translateBy(x: x, y: y)
    let dx = (abs(target.x-feet.x)+recoil)/scale-x, dy = (target.y-feet.y)/scale-y
    let length = hypot(dx,dy)
    c.rotate(by: atan2(dy,dx))
    c.setShadow(offset: .zero, blur: 8, color: zap ? red : mint)
    if t < 2.5 {
      for i in 0..<34 {
        let k = Double(i)
        let u = (t*1.4+k*0.618).truncatingRemainder(dividingBy: 1)
        let r = 8+40*(1-u)
        let a = k*5+t*3+u*u*3
        dot(r*cos(a), r*sin(a), u, i%2 == 0 ? gold : mint)
      }
      Magic.seal(c, radius: 22-5*charge, angle: -t*3)
    } else {
      guard t < 4.1 else { return }
      let strength = ease((4.1-t)/(zap ? 0.1 : 0.35))
      c.setAlpha(strength)
      let reach = length*ease((t-2.5)/(zap ? 0.04 : 0.12))
      c.setLineCap(.round)
      let layers = [(19.0,mint),(12,gold),(7,white),(1,red),(1,mint)]
      for (layer, pair) in layers.enumerated() {
        let (width,color) = pair
        c.setStrokeColor(zap && width > 7 ? red : color)
        c.setLineWidth(width*(zap ? 0.22 : 1)*strength)
        c.move(to: .zero)
        for i in 1...48 {
          let u = Double(i)/48
          let noise = sin(u*25-elapsed*18+Double(layer)*2.8)*sin(.pi*u)
          let bend = zap ? (5*sin(u*170+elapsed*63)+3*sin(u*91-elapsed*37))*sin(.pi*u) : noise*(width == 1 ? 16 : 1)
          c.addLine(to: CGPoint(x: reach*u, y: i == 48 ? 0 : bend))
        }
        c.strokePath()
      }
      c.saveGState()
      c.translateBy(x: reach, y: 0)
      Magic.seal(c, radius: zap ? 11 : 20, angle: elapsed*3)
      Magic.orb(c, radius: zap ? 6 : 14, time: elapsed)
      for i in 0..<14 {
        let u = (elapsed*2.4+Double(i)*0.618).truncatingRemainder(dividingBy: 1)
        let angle = Double(i)*2.4
        let distance = (zap ? 18.0 : 29.0)*u
        dot(distance*cos(angle), distance*sin(angle), 1.3*(1-u), gold)
      }
      c.restoreGState()
    }
    let r = (2+9*charge+sin(t*19))*(zap ? 0.48 : 1)
    Magic.orb(c, radius: r*1.55, time: elapsed)
  }
}
