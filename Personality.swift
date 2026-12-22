import AppKit

enum Mood: String, CaseIterable {
  case royal, curious, impatient, furious, sleepy

  var powers: [Power] {
    switch self {
    case .royal: return [.throne, .shield, .mystic]
    case .curious: return [.play, .float, .mystic]
    case .impatient: return [.float, .bolt, .play]
    case .furious: return [.bolt, .shield, .mystic]
    case .sleepy: return [.nap, .throne, .cool]
    }
  }

  var speed: Double {
    switch self {
    case .royal: return 1
    case .curious: return 1.15
    case .impatient: return 1.35
    case .furious: return 1.5
    case .sleepy: return 0.55
    }
  }

  func decree(working: Bool, previous: String?) -> String {
    let lines: [String]
    switch (self, working) {
    case (.royal, false): lines = ["This Dock is mine.", "Bring me a snack.", "All tabs bow to me."]
    case (.curious, false): lines = ["What’s in that tab?", "I heard a mouse.", "One more experiment?"]
    case (.sleepy, false): lines = ["Guard my nap.", "Five more minutes.", "The throne is so soft."]
    case (.impatient, false): lines = ["Finally, some peace.", "My snack is late."]
    case (.furious, false): lines = ["I need a moment.", "Nobody touch my cape."]
    case (.impatient, true): lines = ["Still thinking?", "My paw is tapping.", "Any day now…"]
    case (.furious, true): lines = ["Enough! Lightning!", "Patience depleted.", "Deploy the claws!"]
    case (.curious, true): lines = ["What’s cooking?", "Let me inspect that.", "A new assignment?"]
    case (.sleepy, true): lines = ["Who woke me?", "This had better be good."]
    case (.royal, true): lines = ["Inspection time.", "Proceed, minion.", "I’m supervising."]
    }
    return lines.filter { $0 != previous }.randomElement()!
  }
}

// Only the mood and its timestamp survive a launch. No job history is stored.
struct Personality {
  private(set) var mood: Mood
  private var changed: Double
  private var busySince: Double?
  private var quietSince: Double?
  private let defaults: UserDefaults?

  init(now: Double, defaults: UserDefaults? = nil) {
    self.defaults = defaults
    changed = defaults?.double(forKey: "MoodSince") ?? now
    let lastSeen = max(changed, defaults?.double(forKey: "MoodLastSeen") ?? changed)
    mood = (0..<1800).contains(now - lastSeen)
      ? Mood(rawValue: defaults?.string(forKey: "Mood") ?? "") ?? .royal : .royal
  }

  mutating func update(now: Double, hour: Int, jobs: [Job]) {
    let next: Mood
    if jobs.isEmpty {
      busySince = nil
      quietSince = quietSince ?? now
      let quiet = now - (quietSince ?? now)
      if quiet < 25 { return }
      next = hour < 6 || hour >= 23 || quiet >= 600 ? .sleepy : .royal
    } else {
      quietSince = nil
      busySince = busySince ?? now
      let oldest = jobs.compactMap(\.since).min().map { $0 / 1000 } ?? now
      let wait = now - min(oldest, busySince ?? now)
      if wait >= 180 { next = .furious }
      else if wait >= 60 || jobs.count >= 3 { next = .impatient }
      else if now - changed < 20 && (mood == .furious || mood == .impatient) { return }
      else { next = .curious }
    }
    guard next != mood else { return }
    mood = next
    changed = now
    defaults?.set(next.rawValue, forKey: "Mood")
    defaults?.set(now, forKey: "MoodSince")
  }
}

// A small metal cat with a scanning visor and twin thrusters.
func drawBot(_ c: CGContext, time: Double, side: Double, scale: Double) {
  guard scale > 0 else { return }
  c.saveGState()
  defer { c.restoreGState() }
  c.translateBy(x: 9 * sin(time * 2 + side), y: 4 * cos(time * 4 + side))
  c.scaleBy(x: scale, y: scale)
  let mint = NSColor(srgbRed: 0.25, green: 1, blue: 0.68, alpha: 1).cgColor
  c.setStrokeColor(mint)
  c.setLineWidth(1)
  c.setFillColor(NSColor(white: 0.19, alpha: 1).cgColor)
  c.move(to: CGPoint(x: -12, y: -9))
  for (x,y) in [(-11,-17),(-5,-12),(5,-12),(11,-17),(12,-9),(10,5),(0,10),(-10,5)] {
    c.addLine(to: CGPoint(x: x, y: y))
  }
  c.closePath()
  c.drawPath(using: .fillStroke)
  c.setFillColor(NSColor.black.cgColor)
  c.fill(CGRect(x: -9, y: -7, width: 18, height: 6))
  c.setShadow(offset: .zero, blur: 4, color: mint)
  c.setFillColor(mint)
  for x in [-5.0, 5.0] {
    c.fill(CGRect(x: x - 2 + 1.8 * sin(time * 5), y: -5, width: 4, height: 2))
    c.fillEllipse(in: CGRect(x: x - 1.5, y: 9, width: 3, height: 5 + 2 * sin(time * 17)))
  }
}

final class ScoutView: NSView {
  var time = 0.0
  override func draw(_ dirtyRect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    c.clear(bounds)
    c.translateBy(x: bounds.midX, y: bounds.midY)
    c.scaleBy(x: 1, y: -1)
    drawBot(c, time: time, side: 1, scale: ease(min(time, 4.75 - time) / 0.5))
  }
}
