// Show.swift: the playlist, the two devices, and who holds the E16.
//
// The E16 has two other drivers on this Mac: Application Audio Mixer (always on, draws its mixer on the rings) and the E16
// Ableton Remote. While LightShow plays on the E16 it is the only sender:
//   - Application Audio Mixer is asked through its own API (127.0.0.1:8855, ~/.mantra/appmixer_api.json): POST /e16
//     {leds_muted: true, screen: 0}; it then sends nothing more (its look stays the same). Its settings are kept and
//     given back at STOP (also after a crash: kept in UserDefaults, given back at the next start).
//   - E16 Ableton Remote (v40 and later) is told "yield 1" on its door 127.0.0.1:11012, again every 2 s; it stops
//     drawing (its knobs keep working) and draws again at "yield 0", or by itself 8 s after the last "yield 1".
//   - At STOP the Remote is let go first, then the Mixer, so the Mixer's look is on top as before. EXIT (the E16 back to
//     its own scene) only when neither of them holds it.
import Foundation
import AppKit
import CoreMIDI
import Combine

struct Item: Codable, Identifiable, Equatable {
    var id = UUID()
    var fig: String
    var on = true
    var seconds: Double = 0       // 0 = once through
    var e16 = true
    var herc = true
    var trans: Trans = .random
    var hold: Double = 2
    /// v2, from a Playground box: its own text, direction, brightness, scroll speed factor (nil: the show's)
    var text: String? = nil
    var dir: Dir? = nil
    var bright: Double? = nil
    var speedK: Double? = nil
    /// v4 PULSE on any figure: how deep the light swells and fades (0...1) and how fast (times a second)
    var pulse: Double? = nil
    var pulseHz: Double? = nil
    var seed: Int { id.uuidString.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFFFF } }
    var figure: Figure? { Figures.byKey[fig] }
    var name: String { figure?.name ?? fig }
}

final class Show: ObservableObject {
    static let shared = Show()
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/LightShow Light Playground", isDirectory: true)
    static var file: URL { dir.appendingPathComponent("playlist.json") }
    let d = UserDefaults.standard

    // MARK: settings (kept)
    @Published var items: [Item] = [] { didSet { save() } }
    @Published var shuffle = false { didSet { d.set(shuffle, forKey: "shuffle") } }
    @Published var text = "ABCDEFGHIJKLMNOPQRSTUVWXYZ" { didSet { d.set(text, forKey: "text") } }
    @Published var speed = 6.0 { didSet { d.set(speed, forKey: "speed") } }
    @Published var useE16 = true { didSet { d.set(useE16, forKey: "useE16"); devicesChanged() } }
    @Published var useHerc = true { didSet { d.set(useHerc, forKey: "useHerc"); devicesChanged() } }
    @Published var link = true { didSet { d.set(link, forKey: "link") } }
    @Published var e16Place = Place(x: 0, y: 0) { didSet { savePlace(e16Place, "e16Place") } }
    @Published var hercPlace = Place(x: 4, y: 1) { didSet { savePlace(hercPlace, "hercPlace") } }
    @Published var dir: Dir = .left { didSet { d.set(dir.rawValue, forKey: "dir") } }
    @Published var folded = false { didSet { d.set(folded, forKey: "folded") } }
    @Published var brightness = 1.0 { didSet { d.set(brightness, forKey: "brightness") } }
    /// v4: the Hercules pads at levels (velocity 1...127) instead of on / off, if they take them (PROBE LEVELS shows it)
    @Published var hercLevels = false { didSet { d.set(hercLevels, forKey: "hercLevels") } }
    @Published var probing = false

    // MARK: state
    @Published var playing = false
    @Published var nowName = ""
    @Published var nowID: UUID?
    @Published var nowT = 0.0
    @Published var nowLen = 0.0
    @Published var e16Connected = false
    @Published var hercConnected = false
    @Published var e16Holder = ""                  // what was asked of the other E16 drivers
    @Published var previewE16: [Px] = Array(repeating: .off, count: 16)
    @Published var previewHerc: Set<String> = []
    @Published var status = "Stopped"

    // MARK: v2 the Playground (Playground.swift): the shows made of boxes and wires, kept in graphs.json
    @Published var graphs: [Graph] = [] { didSet { saveGraphsSoon() } }
    @Published var graphID: UUID? { didSet { d.set(graphID?.uuidString, forKey: "graphID") } }
    private var run: (g: UUID, node: UUID, via: UUID?)?
    private var branch: [UUID: Int] = [:]
    private var graphSave: DispatchWorkItem?
    static var graphsFile: URL { dir.appendingPathComponent("graphs.json") }

    private var order: [UUID] = []
    private var pos = 0
    private var itemStart = Date()
    private var solo: Item?
    private var timer: Timer?
    private var e16: E16Port?
    private var herc: HercPort?
    private var e16Ready = false
    private var lastRings: [Ring] = []
    private var lastRingsAt = Date.distantPast
    private var lastOledKey = ""
    private var lastOledAt = Date.distantPast
    private var lastHercFull = Date.distantPast
    private var yieldAt = Date.distantPast
    private var tickN = 0
    static var log: [(Double, String)] = []
    static func note(_ s: String) {
        log.append((Date().timeIntervalSince1970, s))
        if log.count > 600 { log.removeFirst(100) }
    }

    init() {
        shuffle = d.bool(forKey: "shuffle")
        if let t = d.string(forKey: "text") { text = t }
        if let s = d.object(forKey: "speed") as? Double { speed = s }
        if let v = d.object(forKey: "useE16") as? Bool { useE16 = v }
        if let v = d.object(forKey: "useHerc") as? Bool { useHerc = v }
        if let v = d.object(forKey: "link") as? Bool { link = v }
        if let p = loadPlace("e16Place") { e16Place = p }
        if let p = loadPlace("hercPlace") { hercPlace = p }
        if let s = d.string(forKey: "dir"), let v = Dir(rawValue: s) { dir = v }
        folded = d.bool(forKey: "folded")
        if let b = d.object(forKey: "brightness") as? Double { brightness = b }
        hercLevels = d.bool(forKey: "hercLevels")
        try? FileManager.default.createDirectory(at: Show.dir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: Show.file), let list = try? JSONDecoder().decode([Item].self, from: data), !list.isEmpty {
            items = list.filter { Figures.byKey[$0.fig] != nil }
            // a figure added in a newer version comes in at the end, checked
            for f in Figures.all where !items.contains(where: { $0.fig == f.key }) { items.append(Show.item(f)) }
        } else {
            items = Figures.all.map { Show.item($0) }
        }
        if let data = try? Data(contentsOf: Show.graphsFile), let gs = try? JSONDecoder().decode([Graph].self, from: data) { graphs = gs }
        if graphs.isEmpty { graphs = [Show.sampleGraph()] }
        graphID = d.string(forKey: "graphID").flatMap(UUID.init(uuidString:)).flatMap { id in graphs.contains { $0.id == id } ? id : nil } ?? graphs.first?.id
        Owners.restoreAfterCrash()
        scanDevices()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.scanDevices() }
    }

    static func item(_ f: Figure) -> Item {
        Item(fig: f.key, seconds: f.defaultSeconds, trans: f.key == "alphabet" ? .scroll : .random)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: Show.file, options: .atomic) }
    }
    private func savePlace(_ p: Place, _ k: String) { if let data = try? JSONEncoder().encode(p) { d.set(data, forKey: k) } }
    private func loadPlace(_ k: String) -> Place? { d.data(forKey: k).flatMap { try? JSONDecoder().decode(Place.self, from: $0) } }

    // MARK: devices

    func scanDevices() {
        e16Connected = E16Port.endpoint(destinations: true, port: 1) != nil
        hercConnected = HercPort.endpoint() != nil
    }

    func size(_ dv: Dev) -> (Int, Int) { dv == .e16 ? (4, 4) : (folded ? (4, 4) : (8, 2)) }

    /// The stage: with LINK the devices in their places (one canvas); without, the one device alone.
    func stage(for only: Dev?, _ it: Item? = nil) -> Stage {
        var rects: [Rect] = []
        let devs: [Dev] = only.map { [$0] } ?? activeDevices()
        for dv in devs {
            let (w, h) = size(dv)
            let p = only != nil ? Place(x: 0, y: 0) : (dv == .e16 ? e16Place : hercPlace)
            rects.append(Rect(dev: dv, x: p.x, y: p.y, w: w, h: h))
        }
        if rects.isEmpty { rects = [Rect(dev: .e16, x: 0, y: 0, w: 4, h: 4)] }
        let minX = rects.map { $0.x }.min()!, minY = rects.map { $0.y }.min()!
        rects = rects.map { Rect(dev: $0.dev, x: $0.x - minX, y: $0.y - minY, w: $0.w, h: $0.h) }
        let W = rects.map { $0.x + $0.w }.max()!, H = rects.map { $0.y + $0.h }.max()!
        return Stage(width: W, height: H, rects: rects, dir: it?.dir ?? dir, speed: speed * (it?.speedK ?? 1), text: it?.text ?? text, hold: it?.hold ?? 2, folded: folded)
    }

    func activeDevices(_ it: Item? = nil) -> [Dev] {
        var out: [Dev] = []
        if useE16 && (it?.e16 ?? true) { out.append(.e16) }
        if useHerc && (it?.herc ?? true) { out.append(.herc) }
        return out
    }

    private func devicesChanged() {
        guard playing else { return }
        if !useE16 { releaseE16() } else if e16 == nil { takeE16() }
        if !useHerc { releaseHerc() } else if herc == nil { takeHerc() }
    }

    private func takeE16() {
        guard e16 == nil, e16Connected, let p = E16Port() else { return }
        e16 = p; e16Ready = false; lastRings = []; lastOledKey = ""
        status = "Taking the E16…"
        DispatchQueue.global().async {
            let said = Owners.take()
            _ = p.enterRemote(timeout: 1.5)
            DispatchQueue.main.async {
                guard self.e16 === p else { return }
                self.e16Holder = said; self.e16Ready = true; self.yieldAt = Date()
                Show.note("E16 taken: \(said)")
            }
        }
    }

    private func releaseE16() {
        guard let p = e16 else { return }
        e16 = nil; e16Ready = false
        p.send(E16Message.rings(Array(repeating: Ring(r: 0, g: 0, b: 0, amount: 0), count: 16)))
        p.send(E16Message.clear)
        previewE16 = Array(repeating: .off, count: 16)
        DispatchQueue.global().async {
            let said = Owners.give(port: p)
            DispatchQueue.main.async { self.e16Holder = said; Show.note("E16 given back: \(said)") }
        }
    }

    private func takeHerc() {
        guard herc == nil, hercConnected, let h = HercPort() else { return }
        herc = h; h.dark(); lastHercFull = Date()
        Show.note("Hercules taken")
    }

    private func releaseHerc() {
        guard let h = herc else { return }
        h.dark(); herc = nil; previewHerc = []
        Show.note("Hercules dark, given back")
    }

    // MARK: play

    func play(from id: UUID? = nil) {
        solo = nil; run = nil
        order = items.filter { $0.on }.map { $0.id }
        if shuffle { order.shuffle() }
        guard !order.isEmpty else { status = "Nothing is checked"; return }
        pos = id.flatMap { i in order.firstIndex(of: i) } ?? 0
        start()
    }

    /// One item alone, looping, until STOP or PLAY (PLAY TEXT, the play button of a row, the API).
    func playSolo(_ it: Item) {
        run = nil
        solo = it
        start()
    }

    func playText(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { text = t }
        let base = items.first { $0.fig == "text" } ?? Show.item(Figures.byKey["text"]!)
        var it = base; it.id = UUID(); it.seconds = 0; it.e16 = true; it.herc = true
        playSolo(it)
    }

    private func start() {
        if useE16 { takeE16() }
        if useHerc { takeHerc() }
        itemStart = Date()
        playing = true
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 25, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common); timer = t
        }
        Show.note("PLAY " + (solo.map { "solo " + $0.name } ?? "playlist, \(order.count) items"))
    }

    /// v2: a Playground show: from its START box (or the one given), along the wires; a wire back makes it a loop.
    func playGraph(_ gid: UUID?, from node: UUID? = nil) {
        guard let gid, let g = graphs.first(where: { $0.id == gid }), let first = node ?? g.start ?? g.nodes.first?.id else { status = "The show has no boxes"; return }
        solo = nil; branch = [:]
        let via = g.wires.first { $0.to == first && g.reach(from: first, to: $0.from) }
        run = (gid, first, via?.id)
        start()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        playing = false; solo = nil; run = nil; nowID = nil; nowName = ""; nowT = 0; nowLen = 0
        releaseE16(); releaseHerc()
        status = "Stopped"
        Show.note("STOP")
    }

    func next() {
        guard playing, solo == nil, run != nil || !order.isEmpty else { return }
        advance()
    }

    private func current() -> Item? {
        if let s = solo { return s }
        if let r = run {
            guard let g = graphs.first(where: { $0.id == r.g }), let n = g.node(r.node) else { return nil }
            let w = r.via.flatMap { v in g.wires.first { $0.id == v } }
            return Item(id: n.id, fig: n.fig, on: true, seconds: n.seconds, e16: n.e16, herc: n.herc, trans: w?.trans ?? .random, hold: n.hold,
                        text: n.text, dir: n.dir, bright: n.brightness, speedK: w?.speed, pulse: n.pulse, pulseHz: n.pulseHz)
        }
        guard !order.isEmpty else { return nil }
        let id = order[pos % order.count]
        return items.first { $0.id == id }
    }

    private func advance() {
        if let r = run {
            guard let g = graphs.first(where: { $0.id == r.g }) else { stop(); return }
            let outs = g.wires.filter { $0.from == r.node }
            // the end of a chain without a loop: the show is over
            guard !outs.isEmpty else { stop(); status = "The show ended (no wire goes on; wire the last box back for a loop)"; return }
            let k = branch[r.node, default: 0]; branch[r.node] = k + 1
            let w = outs[k % outs.count]                     // several wires from one box: taken in turn
            run = (r.g, w.to, w.id)
            itemStart = Date()
            return
        }
        pos += 1
        if pos >= order.count {
            pos = 0
            order = items.filter { $0.on }.map { $0.id }
            if shuffle { order.shuffle() }
        }
        itemStart = Date()
    }

    func length(_ it: Item) -> Double {
        guard let f = it.figure else { return 1 }
        if it.seconds > 0 { return it.seconds }
        return Figures.natural(f, trans: it.trans, hold: it.hold, seed: it.seed, st: stageFor(it))
    }

    private func stageFor(_ it: Item) -> Stage {
        let devs = activeDevices(it)
        if link && devs.count > 1 { return withHold(stage(for: nil, it), it) }
        return withHold(stage(for: devs.first ?? .e16, it), it)
    }
    private func withHold(_ s: Stage, _ it: Item) -> Stage {
        // the stage of this item: only its devices
        let devs = activeDevices(it)
        guard devs.count > 0, s.rects.count > 1 else { return s }
        let rects = s.rects.filter { devs.contains($0.dev) }
        return Stage(width: s.width, height: s.height, rects: rects, dir: s.dir, speed: s.speed, text: s.text, hold: it.hold, folded: s.folded)
    }

    private func tick() {
        tickN += 1
        guard playing, var it = current(), let f = it.figure else { return }
        if solo == nil, run == nil, !items.contains(where: { $0.id == it.id && $0.on }) { advance(); return }
        if solo == nil, run == nil, let fresh = items.first(where: { $0.id == it.id }) { it = fresh }
        var t = Date().timeIntervalSince(itemStart)
        let len = length(it)
        if t >= len {
            if solo != nil { itemStart = Date(); t = 0 } else { advance(); return }
        }
        if nowID != it.id { nowID = it.id; nowName = it.name; Show.note("figure \(it.name) (\(String(format: "%.1f", len)) s)") }
        if tickN % 3 == 0 { nowT = t; nowLen = len }
        status = "Playing"

        // draw
        let devs = activeDevices(it)
        var outs: [Dev: Output] = [:], stages: [Dev: Stage] = [:]
        if link && devs.count > 1 {
            let st = stageFor(it)
            let o = Figures.render(f, t: t, trans: it.trans, hold: it.hold, seed: it.seed, st: st)
            for dv in devs { outs[dv] = o; stages[dv] = st }
        } else {
            for dv in devs {
                let st = stage(for: dv, it)
                outs[dv] = Figures.render(f, t: t, trans: it.trans, hold: it.hold, seed: it.seed, st: st); stages[dv] = st
            }
        }

        // v4 PULSE: the item's light swells and fades (a dimmed canvas; the devices' own shows dimmed or, on the Hercules, blinking)
        let depth = max(0, min(1, it.pulse ?? 0))
        let pf = depth > 0 ? 1 - depth * (0.5 - 0.5 * cos(2 * Double.pi * (it.pulseHz ?? 0.5) * t)) : 1
        if pf < 0.999 {
            for dv in Array(outs.keys) {
                guard var o = outs[dv] else { continue }
                o.canvas.px = o.canvas.px.map { $0.scaled(pf) }
                if let r = o.e16Rings { o.e16Rings = r.map { Ring(r: Int(Double($0.r) * pf), g: Int(Double($0.g) * pf), b: Int(Double($0.b) * pf), amount: $0.amount) } }
                if o.hercLeds != nil, pf < 0.35 { o.hercLeds = [] }
                outs[dv] = o
            }
        }

        // the E16
        if let p = e16, e16Ready {
            var rings = Array(repeating: Ring(r: 0, g: 0, b: 0, amount: 0), count: 16)
            var oledKey = "blank", oled: (() -> [UInt8])? = { OLED.title("") }
            if let o = outs[.e16], let st = stages[.e16], let r = st.rects.first(where: { $0.dev == .e16 }) {
                if let own = o.e16Rings { rings = own } else {
                    for row in 0..<4 { for col in 0..<4 {
                        let px = o.canvas[r.x + col, r.y + row]
                        rings[row * 4 + col] = Ring(r: Int(px.r * 127), g: Int(px.g * 127), b: Int(px.b * 127), amount: px.level > 0.02 ? 1 : 0)
                    } }
                }
                if let ol = o.oled { oledKey = o.oledKey; oled = ol }
            }
            let k = max(0.02, min(1, brightness * (it.bright ?? 1)))
            rings = rings.map { Ring(r: Int((Double($0.r) * k).rounded()), g: Int((Double($0.g) * k).rounded()), b: Int((Double($0.b) * k).rounded()), amount: $0.amount) }
            if rings != lastRings || Date().timeIntervalSince(lastRingsAt) > 3 {
                p.send(E16Message.rings(rings)); lastRings = rings; lastRingsAt = Date()
                if tickN % 25 == 0 { Show.note("E16 rings: \(rings.filter { $0.amount > 0 && $0.r + $0.g + $0.b > 0 }.count) lit") }
            }
            if oledKey != lastOledKey, Date().timeIntervalSince(lastOledAt) > 0.08, let make = oled {
                let fb = make()
                if fb.count == 1024 { p.send(E16Message.framebuffer(fb)) }
                lastOledKey = oledKey; lastOledAt = Date()
            }
            if Date().timeIntervalSince(yieldAt) > 2 { yieldAt = Date(); Owners.remoteYield(true) }
            if tickN % 3 == 0 { previewE16 = rings.map { $0.amount > 0 ? Px(r: Double($0.r) / 127, g: Double($0.g) / 127, b: Double($0.b) / 127) : .off } }
        }
        if e16 != nil, !devs.contains(.e16), !lastRings.isEmpty, lastRings.contains(where: { $0.amount > 0 }) {
            let off = Array(repeating: Ring(r: 0, g: 0, b: 0, amount: 0), count: 16)
            e16?.send(E16Message.rings(off)); lastRings = off; previewE16 = Array(repeating: .off, count: 16)
        }

        // the Hercules
        if let h = herc, !probing {
            var on = Set<String>()
            var levels: [String: UInt8] = [:]
            let master = max(0.02, min(1, brightness * (it.bright ?? 1)))
            if let o = outs[.herc], let st = stages[.herc], let r = st.rects.first(where: { $0.dev == .herc }) {
                if let own = o.hercLeds { on = own; for n in own { levels[n] = UInt8(max(1, 127 * master)) } } else {
                    for row in 0..<r.h { for col in 0..<r.w {
                        let lv = o.canvas[r.x + col, r.y + row].level
                        guard let name = HercMap.pad(col: col, row: row, folded: folded) else { continue }
                        if hercLevels {
                            if lv > 0.04 { on.insert(name); levels[name] = UInt8(max(1, min(127, lv * 127 * master))) }
                        } else if lv > 0.3 { on.insert(name); levels[name] = 127 }
                    } }
                    if !on.isEmpty { on.insert("neural logo"); levels["neural logo"] = 127 }
                }
            }
            if !hercLevels { for k in levels.keys { levels[k] = 127 } }
            let full = Date().timeIntervalSince(lastHercFull) > 3
            if full { lastHercFull = Date() }
            let ch = h.show(levels: levels, full: full)
            if tickN % 25 == 0 || (!ch.on.isEmpty && tickN % 5 == 0) { Show.note("HERCULES lit: \(on.sorted().joined(separator: ", "))") }
            if tickN % 3 == 0 { previewHerc = on }
        }
    }

    // MARK: playlist editing

    func move(from: IndexSet, to: Int) { items.move(fromOffsets: from, toOffset: to) }
    func duplicate(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var c = items[i]; c.id = UUID(); items.insert(c, at: i + 1)
    }
    func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    func add(_ f: Figure) { items.append(Show.item(f)) }
    func checkAll(_ on: Bool) { for i in items.indices { items[i].on = on } }

    /// v4 PROBE LEVELS: every pad at velocity 4, 16, 40, 80, 127, a second each, then dark: brighter each step means the
    /// pads take levels (then switch "Brightness by velocity" on); the same light each step means on / off only.
    func probeHerc() {
        guard !probing else { return }
        let h = herc ?? HercPort()
        guard let h else { status = "The Hercules is not connected"; return }
        probing = true
        let steps: [UInt8] = [4, 16, 40, 80, 127, 0]
        for (k, v) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 1.0) {
                var lv: [String: UInt8] = [:]
                for n in HercMap.A + HercMap.B { lv[n] = v }
                h.show(levels: lv, full: true)
                self.status = v > 0 ? "PROBE: pads at velocity \(v)" : "PROBE done"
                Show.note("PROBE pads velocity \(v)")
                if k == steps.count - 1 { self.probing = false }
            }
        }
    }

    // MARK: v2 graphs

    var graphIndex: Int? { graphs.firstIndex { $0.id == graphID } }
    var graph: Graph? { graphIndex.map { graphs[$0] } }
    var playingGraph: UUID? { run?.g }

    private func saveGraphsSoon() {
        graphSave?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if let data = try? JSONEncoder().encode(self.graphs) { try? data.write(to: Show.graphsFile, options: .atomic) }
        }
        graphSave = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    /// The first show: ALPHABET, then a HEART zooming, FIRE turning in, and back to the start (a loop).
    static func sampleGraph() -> Graph {
        let a = Node(fig: "alphabet", x: 220, y: 200), b = Node(fig: "picture-heart", x: 500, y: 200), c = Node(fig: "element-fire", x: 780, y: 200)
        var g = Graph(name: "MY FIRST SHOW", nodes: [a, b, c])
        g.wires = [Wire(from: a.id, to: b.id, trans: .zoomInOut), Wire(from: b.id, to: c.id, trans: .rotate), Wire(from: c.id, to: a.id, trans: .scroll)]
        g.start = a.id
        return g
    }

    /// The checked items of the playlist as a chain of boxes, the last wired back to the first.
    @discardableResult
    func graphFromPlaylist() -> UUID {
        let its = items.filter { $0.on }
        let f = DateFormatter(); f.dateFormat = "d.M. HH:mm"
        var g = Graph(name: "FROM THE PLAYLIST " + f.string(from: Date()))
        for (i, it) in its.enumerated() {
            let row = i / 6, col = row % 2 == 0 ? i % 6 : 5 - i % 6     // a snake, so the wires stay short
            g.nodes.append(Node(fig: it.fig, x: Double(200 + col * 230), y: Double(160 + row * 130), seconds: it.seconds, hold: it.hold,
                                e16: it.e16, herc: it.herc))
        }
        for i in 0..<g.nodes.count where g.nodes.count > 1 {
            let j = (i + 1) % g.nodes.count
            g.wires.append(Wire(from: g.nodes[i].id, to: g.nodes[j].id, trans: its[j].trans))
        }
        g.start = g.nodes.first?.id
        graphs.append(g); graphID = g.id
        return g.id
    }
}

// MARK: the other two drivers of the E16

enum Owners {
    static let restoreKey = "aamRestore"

    static func aamPort() -> Int? {
        let f = NSString(string: "~/.mantra/appmixer_api.json").expandingTildeInPath
        guard let d = FileManager.default.contents(atPath: f), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return (j["port"] as? NSNumber)?.intValue
    }

    static func http(_ method: String, _ path: String, _ body: [String: Any]? = nil) -> [String: Any]? {
        guard let port = aamPort(), let url = URL(string: "http://127.0.0.1:\(port)\(path)") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 1.5)
        r.httpMethod = method
        if let b = body { r.httpBody = try? JSONSerialization.data(withJSONObject: b); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let sem = DispatchSemaphore(value: 0)
        var out: [String: Any]?
        URLSession.shared.dataTask(with: r) { d, _, _ in
            if let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { out = j }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 2)
        return out
    }

    static func remoteRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { ($0.localizedName ?? "").contains("E16 Ableton Remote") || ($0.bundleIdentifier ?? "") == "community.auroville.djmantraabletonremote" }
    }

    static func remoteYield(_ on: Bool) {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return }
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = in_port_t(11012).bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let msg = Array((on ? "yield 1" : "yield 0").utf8)
        _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, msg, msg.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        close(fd)
    }

    /// Asks the others to stand aside; says what it did. Runs off the main thread.
    static func take() -> String {
        var said: [String] = []
        if let e = http("GET", "/e16"), (e["connected"] as? Bool) == true {
            let keep: [String: Any] = ["leds_muted": (e["leds_muted"] as? Bool) ?? false, "screen": (e["screen"] as? NSNumber)?.doubleValue ?? 1]
            if UserDefaults.standard.dictionary(forKey: restoreKey) == nil { UserDefaults.standard.set(keep, forKey: restoreKey) }
            _ = http("POST", "/e16", ["leds_muted": true, "screen": 0])
            said.append("Audio Mixer paused")
            Thread.sleep(forTimeInterval: 0.2)          // its last black frame and OLED CLEAR go out before ours
        }
        if remoteRunning() { remoteYield(true); said.append("E16 Remote told to yield") }
        return said.isEmpty ? "nobody else holds the E16" : said.joined(separator: ", ")
    }

    /// Gives the E16 back: the Remote first, then the Mixer on top; EXIT only when nobody else holds it.
    static func give(port: E16Port) -> String {
        var said: [String] = []
        let remote = remoteRunning()
        if remote { remoteYield(false); said.append("E16 Remote draws again"); Thread.sleep(forTimeInterval: 0.35) }
        var mixer = false
        if let keep = UserDefaults.standard.dictionary(forKey: restoreKey) {
            if http("POST", "/e16", keep) != nil { mixer = true; said.append("Audio Mixer back as it was") }
            UserDefaults.standard.removeObject(forKey: restoreKey)
        } else if let e = http("GET", "/e16"), (e["connected"] as? Bool) == true { mixer = true }
        if !remote && !mixer { port.exitRemote(); said.append("E16 back to its own scene (EXIT)") }
        return said.joined(separator: ", ")
    }

    /// A LightShow that ended without STOP (crash, force quit): the Mixer gets its settings back at the next start.
    static func restoreAfterCrash() {
        guard let keep = UserDefaults.standard.dictionary(forKey: restoreKey) else { return }
        DispatchQueue.global().async {
            if http("POST", "/e16", keep) != nil { UserDefaults.standard.removeObject(forKey: restoreKey) }
            remoteYield(false)
        }
    }
}
