import AppKit
import CryptoKit

struct Aim: Decodable {
  let start, time, x, y: Double
  let matched: Bool
}

struct Job: Codable, Hashable {
  let pane: String
  let terminal: String
  let since: Double?
}
struct Snapshot: Decodable {
  let time: Double
  let jobs: [Job]
}
struct Visit: Encodable {
  let job: Job
  let style: Int
  let start: Double
  var scouts: [Job] = []
  var judgment = false
  var end: Double { start + (judgment ? 7200 : 4750) }
  enum Keys: String, CodingKey { case pane, terminal, since, style, start, end, scouts }
  func encode(to encoder: Encoder) throws {
    var out = encoder.container(keyedBy: Keys.self)
    try out.encode(job.pane, forKey: .pane)
    try out.encode(job.terminal, forKey: .terminal)
    try out.encode(job.since, forKey: .since)
    try out.encode(style, forKey: .style)
    try out.encode(start, forKey: .start)
    try out.encode(end, forKey: .end)
    try out.encode(scouts, forKey: .scouts)
  }
}

struct Queue {
  private var deadlines: [Job: Double] = [:]
  private var previous: Int?
  mutating func update(_ jobs: [Job], now: Double) {
    deadlines = deadlines.filter { jobs.contains($0.key) }
    for job in jobs where deadlines[job] == nil {
      deadlines[job] = min(now, job.since ?? now) + 5000
    }
  }
  func next(_ now: Double) -> Job? {
    deadlines.filter { $0.value <= now }.min {
      $0.value == $1.value ? $0.key.pane < $1.key.pane : $0.value < $1.value
    }?.key
  }
  mutating func schedule(_ job: Job, now: Double) -> Visit {
    let style = (0...3).filter { $0 != previous }.randomElement()!
    previous = style
    let visit = Visit(job: job, style: style, start: now + 650)
    deadlines[job] = visit.end + .random(in: 45000...90000)
    return visit
  }
}

final class Supervisor {
  let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Application Support/Mochi Dock")
  var queue = Queue()
  var visit: Visit?
  var aim: Aim?
  private(set) var jobs: [Job] = []
  private(set) var scouts: [Int: Aim] = [:]
  private var window: CGRect?
  var visible: Bool { window != nil }

  // Window Server lists windows front to back. Ignore menu bars and floating pets.
  private func frontWindow(_ pid: pid_t) -> CGRect? {
    guard let windows = CGWindowListCopyWindowInfo(
      [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return nil }
    for entry in windows {
      guard entry[kCGWindowLayer as String] as? Int == 0,
        (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0,
        let raw = entry[kCGWindowBounds as String] as? [String: Any],
        let frame = CGRect(dictionaryRepresentation: raw as CFDictionary),
        frame.width >= 110, frame.height >= 70 else { continue }
      return entry[kCGWindowOwnerPID as String] as? Int32 == pid ? frame : nil
    }
    return nil
  }

  private func position(_ point: Aim) -> Aim? {
    guard let frame = window, point.x >= 0, point.y >= 70,
      point.x + 110 <= frame.width, point.y <= frame.height else { return nil }
    return Aim(start: point.start, time: point.time, x: frame.minX + point.x,
      y: frame.minY + point.y, matched: point.matched)
  }
  private var lastRead = 0.0
  private var command: URL { root.appendingPathComponent("visit.json") }
  static var now: Double { Date().timeIntervalSince1970 * 1000 }

  func poll(_ now: Double) {
    let app = NSWorkspace.shared.frontmostApplication
    let foreground = app?.bundleIdentifier == "dev.herdr.app"
    if !foreground {
      window = nil
      if visit != nil { cancel() }
    }
    guard now - lastRead >= 200 || now < lastRead else { return }
    window = foreground ? app.flatMap { frontWindow($0.processIdentifier) } : nil
    if !visible && visit != nil { cancel() }
    lastRead = now
    jobs = []
    if let data = try? Data(contentsOf: root.appendingPathComponent("active.json")),
      let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
      (0...1400).contains(now - snapshot.time)
    {
      jobs = snapshot.jobs
    }
    queue.update(jobs, now: now)
    if let visit {
      func read(_ name: String) -> Aim? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(name)),
          let point = try? JSONDecoder().decode(Aim.self, from: data), point.start == visit.start,
          point.matched, abs(now - point.time) < 850 else { return nil }
        return position(point)
      }
      aim = read("aim.json")
      scouts.removeAll()
      for (i, job) in visit.scouts.enumerated() where jobs.contains(job) {
        scouts[i] = read("scout-\(i).json")
      }
    }
    if let visit, !jobs.contains(visit.job) || now >= visit.end { cancel() }
  }
  func send(_ job: Job, now: Double, bots: Bool) {
    var target = queue.schedule(job, now: now)
    if bots { target.scouts = Array(jobs.filter { $0 != job }.shuffled().prefix(2)) }
    deliver(target)
  }

  // Ask the existing pane bridge for a live position without teleporting the pet.
  func aimJudgment(at job: Job, now: Double) {
    guard visible, visit == nil, jobs.contains(job), job.since != nil else { return }
    deliver(Visit(job: job, style: 0, start: now, judgment: true))
  }

  private func deliver(_ target: Visit) {
    do {
      try JSONEncoder().encode(target).write(to: command, options: .atomic)
      visit = target
    } catch { NSLog("Mochi visit could not be delivered: %@", error.localizedDescription) }
  }
  func cancel() {
    for i in 0..<2 {
      try? FileManager.default.removeItem(at: root.appendingPathComponent("scout-\(i).json"))
    }
    scouts.removeAll()
    visit = nil
    aim = nil
    try? FileManager.default.removeItem(at: command)
  }

  // Install only the dedicated copy. Never overwrite an existing layout or edited mod.
  func setup() throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    cancel()
    let home = fm.homeDirectoryForCurrentUser
    let folder = home.appendingPathComponent(".config/herdr-app")
    let source = Bundle.main.resourceURL!.appendingPathComponent("Herdr")
    let layout = "layouts/mochi-terminals.json"
    guard fm.fileExists(atPath: folder.appendingPathComponent("layouts/terminals.json").path) else {
      return
    }
    for name in ["mods/mochi-pane", layout] {
      let target = folder.appendingPathComponent(name)
      if !fm.fileExists(atPath: target.path) {
        try fm.copyItem(at: source.appendingPathComponent(name), to: target)
      }
    }
    // Upgrade the shipped v1 header only when its contents are unchanged.
    let script = "mods/mochi-pane/main.js"
    let installed = folder.appendingPathComponent(script)
    let old = try Data(contentsOf: installed)
    let published = [
      "31787a35473bbf48d3353c1ea87392ba435e2971f14c755ed833a9a852ae4672",
      "683bb73e2cad09e071c218efa30456277416d38544996f16210b06a2d1a8da77",
      "11b8f3423657bdfbb01137afd11824af8994f158bb09211a8362e75c003dfff0",
      "bf3b1d0474b0f7bd69d158cfb912e09e67dcb20a7ca665e3d1fa1d3f1fedc332",
      "386248c0309841e36fd5b03e5e90292612c5ecc9602ff4ce3df47505c9c5902d",
      "aac12f8bb8bff00984a5b1933b15472fc2ef51e855e354ce6226177d65a3019d",
    ]
    if published.contains(SHA256.hash(data: old).map({ String(format: "%02x", $0) }).joined()) {
      try Data(contentsOf: source.appendingPathComponent(script)).write(
        to: installed, options: .atomic)
    }
    let marker = root.appendingPathComponent("layout-enabled")
    guard !fm.fileExists(atPath: marker.path),
      let shared = try JSONSerialization.jsonObject(
        with: Data(contentsOf: folder.appendingPathComponent("shared.json"))) as? [String: Any],
      shared["layout"] as? String == "terminals"
    else { return }
    let process = Process()
    process.executableURL = home.appendingPathComponent(".local/bin/herdr-app")
    process.arguments = ["do", "layout.switch", "{\"name\":\"mochi-terminals\"}"]
    process.terminationHandler = { task in
      if task.terminationStatus == 0 { try? Data().write(to: marker) }
    }
    try process.run()
  }
}

// Herdr supplies "since" only for a matching working agent. A missed
// snapshot or tab switch must not rearm the same run.
struct JudgmentTimer {
  private var fired: [String: Double] = [:]
  private var retryAfter: [Job: Double] = [:]

  mutating func candidate(_ jobs: [Job], now: Double, manual: Bool) -> Job? {
    retryAfter = retryAfter.filter { $0.value > now }
    return jobs.filter { job in
      guard let start = job.since, start > 0, start <= now else { return false }
      return manual || (now - start >= 300_000 && fired[job.terminal] != start
        && retryAfter[job] == nil)
    }.min { ($0.since ?? now) < ($1.since ?? now) }
  }

  mutating func attempting(_ job: Job, now: Double) {
    retryAfter[job] = now + 10_000
  }

  mutating func markFired(_ job: Job) {
    fired[job.terminal] = job.since
  }
}
