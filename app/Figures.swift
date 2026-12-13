// Figures.swift: every figure LightShow plays. Each is a function of time drawing on the stage (Canvas.swift), or, for the
// two devices' own shows, straight on that device:
//   TEXT        ALPHABET (A to Z, letter by letter), SCROLLING TEXT (what Marko types)
//   ELEMENTS    WATER (falling rain), FIRE (flames), EARTH (a turning globe), AIR (wind), ETHER (twinkling space)
//   HERCULES    the five scenes of MIX_ULTRA_MAPPER tools/lightshow.py, each also drawn for the E16's 4 x 4
//   E16 SHOW    PRESENT THE OXI, the E16 remote's own show (22 pictures, sweeps, crossfades)
//   ASCII ART   20 drawings; E16 PICTURES the 22 pictures one by one; both with the transitions (Trans)
import Foundation

enum Kind {
    case present, icon(Icon), alphabet, text, herc(Int), element(Int), light(Int)
}

struct Figure: Identifiable {
    let key: String, name: String, group: String, kind: Kind
    var id: String { key }
    var takesTrans: Bool { switch kind { case .icon, .alphabet: return true; default: return false } }
    /// seconds a new playlist item gets; 0 = once through (its natural length)
    var defaultSeconds: Double {
        switch kind { case .present: return 30; case .herc, .element, .light: return 12; default: return 0 }
    }
}

struct Output {
    var canvas: Canvas
    var e16Rings: [Ring]? = nil          // the E16's own show, ring by ring
    var hercLeds: Set<String>? = nil     // the Hercules' own scenes, every LED by name
    var oledKey = ""
    var oled: (() -> [UInt8])? = nil
}

enum Figures {
    static let elementNames = ["WATER", "FIRE", "EARTH", "AIR", "ETHER"]
    static let elementSubs = ["FALLING RAIN", "BURNING FIRE", "TURNING EARTH", "BLOWING WIND", "TWINKLING SPACE"]
    static let hercNames = ["CHASE", "MIRROR PULSE", "SPARKLE", "COLUMN SWEEP", "BREATHING"]

    static let all: [Figure] = {
        var f: [Figure] = [
            Figure(key: "alphabet", name: "ALPHABET A-Z", group: "TEXT", kind: .alphabet),
            Figure(key: "text", name: "SCROLLING TEXT", group: "TEXT", kind: .text),
        ]
        for (i, n) in elementNames.enumerated() { f.append(Figure(key: "element-\(n.lowercased())", name: n, group: "ELEMENTS", kind: .element(i))) }
        for (i, n) in hercNames.enumerated() { f.append(Figure(key: "herc-\(i + 1)", name: n, group: "HERCULES SCENES", kind: .herc(i))) }
        for (i, n) in lightNames.enumerated() { f.append(Figure(key: "light-" + n.lowercased().replacingOccurrences(of: " ", with: "-"), name: n, group: "LIGHT AND SPACE", kind: .light(i))) }
        f.append(Figure(key: "present", name: "PRESENT THE OXI", group: "E16 SHOW", kind: .present))
        for ic in Icons.art { f.append(Figure(key: "art-" + ic.name.lowercased().replacingOccurrences(of: " ", with: "-"), name: ic.name, group: "ASCII ART", kind: .icon(ic))) }
        for ic in Icons.pictures { f.append(Figure(key: "picture-" + ic.name.lowercased().replacingOccurrences(of: " ", with: "-"), name: ic.name, group: "E16 PICTURES", kind: .icon(ic))) }
        return f
    }()
    static let byKey: [String: Figure] = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })
    static func find(_ s: String) -> Figure? {
        if let f = byKey[s] { return f }
        let u = s.uppercased()
        return all.first { $0.name == u } ?? all.first { $0.name.contains(u) || $0.key.contains(s.lowercased()) }
    }
    static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    // MARK: lengths

    /// Which cycle of a transition figure is running at t, and where in it.
    static func cycleAt(_ t: Double, _ tr: Trans, _ st: Stage, hold: Double, seed: Int) -> (Trans, Double, Int) {
        var tt = max(0, t), n = 0
        while n < 10000 {
            let r = tr.resolved(seed + n)
            let len = r.cycle(st, hold: hold)
            if tt < len { return (r, tt, n) }
            tt -= len; n += 1
        }
        return (tr.resolved(seed), 0, 0)
    }

    static func natural(_ f: Figure, trans: Trans, hold: Double, seed: Int, st: Stage) -> Double {
        switch f.kind {
        case .icon: return trans.resolved(seed).cycle(st, hold: hold)
        case .alphabet:
            if trans == .scroll { return Double(strip(String(alphabet), gap: st.dir.vertical ? st.height : st.width, vertical: st.dir.vertical).len + extent(st)) / max(0.5, st.speed) }
            return (0..<alphabet.count).reduce(0.0) { $0 + trans.resolved(seed + $1).cycle(st, hold: hold) }
        case .text: return Double(strip(st.text, gap: 1, vertical: st.dir.vertical).len + extent(st)) / max(0.5, st.speed)
        case .present: return Double(Present.pictures.count) * (Present.change + Present.hold)
        case .herc, .element, .light: return 12
        }
    }

    static func extent(_ st: Stage) -> Int { st.dir.vertical ? st.height : st.width }

    // MARK: drawing

    static func render(_ f: Figure, t: Double, trans: Trans, hold: Double, seed: Int, st: Stage) -> Output {
        var out = Output(canvas: Canvas(st.width, st.height))
        switch f.kind {
        case .icon(let ic):
            let (tr, tau, _) = cycleAt(t, trans, st, hold: hold, seed: seed)
            let pose = tr.pose(tau, st, hold: hold)
            Sprite.draw(ic.cells(), into: &out.canvas, stage: st, pose: pose)
            oledPose(&out, ic.ascii, pose, st)
        case .alphabet:
            if trans == .scroll {
                drawStrip(String(alphabet), gap: Figures.extent(st), t: t, st: st, into: &out)
            } else {
                let (tr, tau, n) = cycleAt(t, trans, st, hold: hold, seed: seed)
                let ch = alphabet[n % alphabet.count]
                let pose = tr.pose(tau, st, hold: hold)
                Sprite.draw(PixelFont.cells(ch, hue: Double(n) * 0.083), into: &out.canvas, stage: st, pose: pose)
                oledPose(&out, [String(ch)], pose, st)
            }
        case .text:
            drawStrip(st.text, gap: 1, t: t, st: st, into: &out)
        case .present:
            let (rings, k) = Present.rings(at: t)
            out.e16Rings = rings
            let only = Stage(width: st.width, height: st.height, rects: st.rects.filter { $0.dev == .herc }, dir: st.dir, speed: st.speed, text: st.text, hold: st.hold, folded: st.folded)
            Sprite.draw(Icons.pictures[k].cells(), into: &out.canvas, stage: only, pose: Pose())
            out.oledKey = "present\(k)"
            let pic = Present.pictures[k]
            out.oled = { Present.framebuffer(pic, k) }
        case .herc(let n):
            hercScene(n, t: t, into: &out)
            let name = hercNames[n]
            out.oledKey = "herc\(n)"
            out.oled = { OLED.title(name, "HERCULES SCENE") }
        case .light(let n):
            light(n, t: t, st: st, into: &out)
        case .element(let n):
            element(n, t: t, st: st, into: &out.canvas)
            let name = elementNames[n], sub = elementSubs[n]
            out.oledKey = "element\(n)"
            out.oled = { OLED.title(name, sub) }
        }
        return out
    }

    /// The E16's screen follows the LEDs' figure: the same move, scale and turn.
    static func oledPose(_ out: inout Output, _ lines: [String], _ pose: Pose, _ st: Stage) {
        guard pose.visible else { out.oledKey = "blank"; out.oled = { OLED.draw { _, _, _ in } }; return }
        let dx = pose.dx / st.travel * 140, dy = pose.dy / st.travel * 80
        out.oledKey = "\(lines.first ?? "")|\(Int(dx / 3))|\(Int(dy / 3))|\(Int(pose.scale * 20))|\(Int(pose.angle * 10))"
        out.oled = { OLED.ascii(lines, dx: dx, dy: dy, scale: pose.scale, angle: pose.angle) }
    }

    // MARK: text

    /// A text as LED cells: in a row (4 high) or one letter under the other (4 wide), `gap` empty cells between letters.
    static func strip(_ text: String, gap: Int, vertical: Bool) -> (cells: [[Px?]], len: Int) {
        let chars = Array(text.isEmpty ? " " : text)
        if vertical {
            var rows: [[Px?]] = []
            for (i, ch) in chars.enumerated() {
                let g = PixelFont.cells(ch, hue: Double(i) * 0.083)
                let w = g.first?.count ?? 0, pad = max(0, (4 - w) / 2)
                for r in g { rows.append(Array(repeating: nil, count: pad) + r + Array(repeating: nil, count: max(0, 4 - pad - r.count))) }
                for _ in 0..<gap { rows.append(Array(repeating: nil, count: 4)) }
            }
            return (rows, rows.count)
        }
        var rows: [[Px?]] = Array(repeating: [], count: 4)
        for (i, ch) in chars.enumerated() {
            let g = PixelFont.cells(ch, hue: Double(i) * 0.083)
            for r in 0..<4 { rows[r] += g[r] + Array(repeating: nil, count: gap) }
        }
        return (rows, rows[0].count)
    }

    static func drawStrip(_ text: String, gap: Int, t: Double, st: Stage, into out: inout Output) {
        let v = st.dir.vertical
        let (cells, len) = strip(text, gap: gap, vertical: v)
        let o = Int(floor(t * max(0.5, st.speed)))
        let W = st.width, H = st.height
        let sq = (!v && H < 4) ? 2 : 1                     // a 2-row device alone: two letter rows in one LED row
        var x0 = 0, y0 = 0
        switch st.dir {
        case .left: x0 = W - o; y0 = sq == 2 ? 0 : (H - 4) / 2
        case .right: x0 = -len + o; y0 = sq == 2 ? 0 : (H - 4) / 2
        case .up: y0 = H - o; x0 = (W - 4) / 2
        case .down: y0 = -len + o; x0 = (W - 4) / 2
        }
        for y in 0..<H { for x in 0..<W {
            let sx = x - x0
            for sub in 0..<sq {
                let sy = (y - y0) * sq + sub
                guard sy >= 0, sy < cells.count, sx >= 0, sx < cells[sy].count, let p = cells[sy][sx] else { continue }
                out.canvas.add(x, y, p)
            }
        } }
        // the screen: the same text in big letters, at the same point of its way
        let total = Double(len + (v ? H : W))
        let f = min(1, max(0, Double(o) / total))
        let shown = text.isEmpty ? " " : text
        if v {
            let full = Double(shown.count * 46 + 64)
            let y = st.dir == .up ? 64 - f * full : -Double(shown.count * 46) + f * full
            out.oledKey = "v\(Int(y / 2))"
            out.oled = { OLED.scroll(shown, x: 0, y: y, vertical: true) }
        } else {
            let tw = OLED.width(shown)
            let x = st.dir == .left ? 128 - f * (tw + 128) : -tw + f * (tw + 128)
            out.oledKey = "h\(Int(x / 2))"
            out.oled = { OLED.scroll(shown, x: x, y: 0, vertical: false) }
        }
    }

    // MARK: the Hercules scenes (tools/lightshow.py), on the Hercules as they were, and on the E16's 4 x 4

    static func hercScene(_ n: Int, t: Double, into out: inout Output) {
        let A = HercMap.A, B = HercMap.B, BTN = HercMap.buttons
        var leds = Set<String>()
        var rings = Array(repeating: Ring(r: 0, g: 0, b: 0, amount: 0), count: 16)
        func lit(_ i: Int, _ hue: Double, _ v: Double = 1) {
            guard i >= 0, i < 16 else { return }
            let c = Present.wheel(hue, v); rings[i] = Ring(r: Int(c.0), g: Int(c.1), b: Int(c.2), amount: 1)
        }
        switch n {
        case 0:   // chase round both pad grids
            let step = Int(t / 0.09)
            var ring: [String] = Array(A[0..<4])
            ring += Array(B[0..<4]); ring += Array(B[4..<8].reversed()); ring += Array(A[4..<8].reversed())
            let i = step % ring.count
            leds = [ring[i], ring[(i + 1) % ring.count], "neural logo"]
            let per = [0, 1, 2, 3, 7, 11, 15, 14, 13, 12, 8, 4]
            let j = step % per.count
            lit(per[j], t * 0.1); lit(per[(j + 1) % per.count], t * 0.1 + 0.05)
        case 1:   // mirror pulse
            let step = Int(t / 0.12), i = step % 8
            leds = [A[i], B[7 - i], BTN[step % 7], BTN[7 + (step % 7)]]
            let k = step % 16
            lit(k, Double(step) * 0.04); lit(15 - k, Double(step) * 0.04 + 0.5)
        case 2:   // sparkle
            let step = Int(t / 0.15)
            let names = HercMap.names
            var pick = Set<String>()
            var s = step * 131
            while pick.count < 9 { pick.insert(names[Int(Hash.h(s) * Double(names.count)) % names.count]); s += 1 }
            leds = pick
            for i in 0..<16 where Hash.h(step * 16 + i + 7) < 0.33 { lit(i, Hash.h(step * 16 + i + 99)) }
        case 3:   // columns sweep left to right across both decks
            let step = Int(t / 0.08)
            var cols: [[String]] = []
            for k in 0..<4 { cols.append([A[k], A[k + 4]]) }
            for k in 0..<4 { cols.append([B[k], B[k + 4]]) }
            var c = step % 16; c = c < 8 ? c : 15 - c
            leds = Set(cols[c]).union([c < 4 ? "phones 1" : "phones 2"])
            let e = c / 2
            for r in 0..<4 { lit(r * 4 + e, Double(c) * 0.12) }
        default:  // breathing: all on / buttons alternating
            let step = Int(t / 0.2)
            let on = (step / 4) % 2 == 0
            leds = on ? Set(HercMap.names) : Set(BTN.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element })
            let v = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 2.4))
            for i in 0..<16 where on || (i / 4 + i % 4) % 2 == 0 { lit(i, t * 0.03, v) }
        }
        out.hercLeds = leds
        out.e16Rings = rings
    }

    // MARK: light and space (Marko, 13.12.2026: "add pulsations with levels of light ... blinking of the LCD matrix display ...
    // stars on the encoders and also star kind of flying speed of light through the universe ... imagination to the max")

    static let lightNames = ["PULSE", "HEARTBEAT", "WAVE OF LIGHT", "STROBE", "DISPLAY BLINK", "STARFIELD", "HYPERSPACE",
                             "AURORA", "RAIN OF SPARKS", "COMET", "GALAXY SPIN", "FIREFLIES", "SUNRISE"]

    /// A point on the way the show runs (dir): a = distance along it (grows with the movement), l = the lane across it.
    static func cell(_ a: Int, _ l: Int, _ st: Stage) -> (Int, Int) {
        switch st.dir {
        case .right: return (a, l)
        case .left: return (st.width - 1 - a, l)
        case .down: return (l, a)
        case .up: return (l, st.height - 1 - a)
        }
    }

    static func light(_ n: Int, t: Double, st: Stage, into out: inout Output) {
        let W = st.width, H = st.height
        let len = st.dir.vertical ? H : W, lanes = st.dir.vertical ? W : H
        let name = lightNames[n]
        out.oledKey = "light\(n)"
        out.oled = { OLED.title(name) }
        switch n {
        case 0:   // PULSE: everything swells and fades together, the colour turning slowly
            let v = 0.06 + 0.94 * pow(0.5 - 0.5 * cos(t * 2 * Double.pi / 3.2), 1.6)
            for y in 0..<H { for x in 0..<W { out.canvas.add(x, y, Px.hue(t * 0.02 + 0.55 + Double(x + y) * 0.01).scaled(v)) } }
        case 1:   // HEARTBEAT: lub-dub, 66 a minute, red
            let p = t.truncatingRemainder(dividingBy: 60.0 / 66) / (60.0 / 66)
            let e = exp(-pow(p / 0.07, 2)) + 0.75 * exp(-pow((p - 0.22) / 0.07, 2)) + exp(-pow((p - 1) / 0.07, 2))
            let v = 0.05 + 0.95 * min(1, e)
            for y in 0..<H { for x in 0..<W { out.canvas.add(x, y, Px(r: 1, g: 0.02, b: 0.06).scaled(v)) } }
            out.oledKey = "heart\(v > 0.5)"
            let big = v > 0.5
            out.oled = { OLED.title(big ? "♥" : "♡", "HEARTBEAT") }
        case 2:   // WAVE OF LIGHT: a crest of brightness running across the whole canvas the way of the show
            for a in 0..<len { for l in 0..<lanes {
                let v = pow(0.5 + 0.5 * sin(Double(a) * 0.9 - t * 4), 3)
                let (x, y) = cell(a, l, st)
                out.canvas.add(x, y, Px.hue(0.5 + Double(a) * 0.03 + t * 0.01).scaled(v))
            } }
        case 3:   // STROBE: white flashes, 2.5 a second (photosensitivity: never more than 3 a second)
            let on = t.truncatingRemainder(dividingBy: 0.4) < 0.07
            if on { for y in 0..<H { for x in 0..<W { out.canvas.add(x, y, Px(r: 1, g: 1, b: 1)) } } }
            out.oledKey = "strobe\(on)"
            out.oled = { OLED.full(on) }
        case 4:   // DISPLAY BLINK: the E16's screen all lit and dark, once a second; the lights with it
            let on = t.truncatingRemainder(dividingBy: 1.0) < 0.5
            for y in 0..<H { for x in 0..<W { out.canvas.add(x, y, on ? Px(r: 0.9, g: 0.95, b: 1) : Px(r: 0, g: 0.02, b: 0.08)) } }
            out.oledKey = "blink\(on)"
            out.oled = { OLED.full(on) }
        case 5:   // STARFIELD: stars on the rings and pads twinkling, drifting slowly; the screen a sky of stars
            for y in 0..<H { for x in 0..<W {
                let i = y * W + x
                let tw = pow(max(0, sin(t * (0.5 + Hash.h(i) * 1.2) + Hash.h(i + 99) * 6.28)), 8)
                out.canvas.add(x, y, (Hash.h(i + 3) < 0.7 ? Px(r: 1, g: 1, b: 1) : Px(r: 0.6, g: 0.7, b: 1)).scaled(tw))
            } }
            out.oledKey = "stars\(Int(t * 10))"
            out.oled = { OLED.stars(t) }
        case 6:   // HYPERSPACE: stars streaking past, faster and faster, across the Hercules and on into the E16
            let speed = 3 + min(30, t * t * 0.5)
            for k in 0..<max(3, lanes * 2) {
                let lane = Int(Hash.h(k * 17) * Double(lanes)) % max(1, lanes)
                let pos = t * speed * (0.7 + 0.6 * Hash.h(k + 40)) + Hash.h(k + 90) * Double(len + 8)
                let a0 = Int(floor(pos.truncatingRemainder(dividingBy: Double(len + 8)))) - 4
                let tail = 1 + Int(speed / 7)
                for k2 in 0...tail {
                    let (x, y) = cell(a0 - k2, lane, st)
                    let v = k2 == 0 ? 1 : 0.6 / Double(k2)
                    out.canvas.add(x, y, Px(r: 0.75, g: 0.85, b: 1).scaled(v))
                }
            }
            out.oledKey = "warp\(Int(t * 12))"
            out.oled = { OLED.warp(t, speed: speed) }
        case 7:   // AURORA: slow curtains of green, cyan and violet
            for y in 0..<H { for x in 0..<W {
                let v = 0.5 + 0.5 * sin(Double(x) * 0.6 + t * 1.1 + sin(Double(y) * 0.8 + t * 0.7) * 1.5)
                let h = 0.33 + 0.25 * (0.5 + 0.5 * sin(t * 0.3 + Double(x) * 0.2))
                out.canvas.add(x, y, Px.hue(h).scaled(0.1 + 0.9 * v * v))
            } }
        case 8:   // RAIN OF SPARKS: orange and gold sparks falling the way of the show, glowing out
            for l in 0..<lanes {
                let sp = 4 + 4 * Hash.h(l + 7), ph = Hash.h(l + 70) * 10
                let head = (t * sp + ph).truncatingRemainder(dividingBy: Double(len + 4)) - 1
                for a in 0..<len {
                    let d = head - Double(a)
                    guard d >= 0, d < 3 else { continue }
                    let (x, y) = cell(a, l, st)
                    out.canvas.add(x, y, (d < 1 ? Px(r: 1, g: 0.85, b: 0.3) : Px(r: 1, g: 0.3, b: 0)).scaled(d < 1 ? 1 : 0.5 / d))
                }
            }
        case 9:   // COMET: a white head with a cyan tail, swinging across the canvas
            let pos = (t * 5).truncatingRemainder(dividingBy: Double(len + 8)) - 4
            for k in 0..<6 {
                let a = pos - Double(k) * 0.8
                let l = Double(lanes - 1) / 2 + Double(lanes - 1) / 2 * sin(a * 0.5 + t)
                let (x, y) = cell(Int(floor(a)), Int(l.rounded()), st)
                out.canvas.add(x, y, (k == 0 ? Px(r: 1, g: 1, b: 1) : Px(r: 0.2, g: 0.8, b: 1)).scaled(k == 0 ? 1 : 0.7 / Double(k)))
            }
        case 10:  // GALAXY SPIN: in every device two spiral arms turning round a bright core
            for r in st.rects {
                let cx = Double(r.w - 1) / 2, cy = Double(r.h - 1) / 2, maxR = max(cx, cy) + 0.5
                for ly in 0..<r.h { for lx in 0..<r.w {
                    let dx = Double(lx) - cx, dy = Double(ly) - cy
                    let rr = sqrt(dx * dx + dy * dy), ang = atan2(dy, dx)
                    let arm = pow(0.5 + 0.5 * cos(2 * (ang - t * 1.4) - rr * 1.6), 2)
                    let v = min(1, arm * (1 - rr / maxR * 0.4) + max(0, 0.8 - rr) )
                    let col = rr < 0.9 ? Px(r: 1, g: 0.9, b: 1) : Px(r: 0.55, g: 0.2, b: 1)
                    out.canvas.add(r.x + lx, r.y + ly, col.scaled(v))
                } }
            }
        case 11:  // FIREFLIES: a few soft yellow-green lights coming and going
            for k in 0..<max(4, W * H / 6) {
                let period = 2.5 + Hash.h(k + 5) * 2
                let cyc = Int((t + Hash.h(k) * period) / period)
                let p = ((t + Hash.h(k) * period).truncatingRemainder(dividingBy: period)) / period
                let x = Int(Hash.h(k * 31 + cyc * 7) * Double(W)) % W, y = Int(Hash.h(k * 13 + cyc * 11) * Double(H)) % H
                out.canvas.add(x, y, Px(r: 0.75, g: 1, b: 0.12).scaled(pow(sin(Double.pi * p), 2)))
            }
        default:  // SUNRISE: the night red at the bottom, then orange, gold, and a full bright day over twelve seconds
            let p = min(1, t / 12)
            for y in 0..<H { for x in 0..<W {
                let h = Double(H - 1 - y) / Double(max(1, H - 1))          // 0 at the bottom
                let v = max(0, min(1, p * 1.7 - h * 0.7))
                let col = p < 0.35 ? Px(r: 0.8, g: 0.05, b: 0.02) : (p < 0.7 ? Px(r: 1, g: 0.4, b: 0.05) : Px(r: 1, g: 0.85, b: 0.5))
                out.canvas.add(x, y, col.scaled(v))
            } }
            out.oledKey = "sun\(Int(p * 20))"
            out.oled = { OLED.sunrise(p) }
        }
    }

    // MARK: the five elements (Marko, 13.12.2026: "Falling rain, that's water. Fire is burning fire. Earth is rotating earth.")

    static let earthMap = ["..##....###....#", ".####..#####..##", "..###...###....#", "...#.....#......"]

    static func element(_ n: Int, t: Double, st: Stage, into c: inout Canvas) {
        let W = c.width, H = c.height
        switch n {
        case 0:   // WATER: drops falling, each column its own speed, a bright head and a short tail
            for x in 0..<W {
                let speed = 3 + 3 * Hash.h(x + 11), phase = Hash.h(x + 31) * 10
                let period = Double(H) + 3
                let head = (t * speed + phase).truncatingRemainder(dividingBy: period) - 1
                for y in 0..<H {
                    let d = head - Double(y)
                    if d >= 0 && d < 1 { c.add(x, y, Px(r: 0.25, g: 0.65, b: 1)) }
                    else if d >= 1 && d < 2.2 { c.add(x, y, Px(r: 0.02, g: 0.15, b: 0.5)) }
                }
            }
        case 1:   // FIRE: flames from the bottom, red at the root, orange, yellow at the tips, flickering
            for x in 0..<W {
                let noise = (sin(t * 6.3 + Double(x) * 1.7) + sin(t * 9.1 + Double(x) * 0.7 + Hash.h(x) * 6)) / 4 + 0.5
                let h = Double(H) * (0.4 + 0.5 * noise)
                for y in 0..<H {
                    let yb = Double(H - 1 - y)
                    guard yb < h else { continue }
                    let f = yb / max(0.5, h)
                    let flick = 0.75 + 0.25 * sin(t * 17 + Double(x * 3 + y))
                    let col = f < 0.4 ? Px(r: 1, g: 0.06, b: 0) : (f < 0.75 ? Px(r: 1, g: 0.38, b: 0) : Px(r: 1, g: 0.8, b: 0.1))
                    c.add(x, y, col.scaled(flick))
                }
            }
        case 2:   // EARTH: in every device a globe turning, land green, sea blue, the corners dark
            let o = Int(floor(t * 2.5))
            for r in st.rects {
                for ly in 0..<r.h { for lx in 0..<r.w {
                    if r.w == 4 && r.h == 4 && (lx == 0 || lx == 3) && (ly == 0 || ly == 3) { continue }
                    let row = earthMap[min(3, ly * 4 / max(1, r.h))]
                    let chars = Array(row)
                    let land = chars[((lx + o) % chars.count + chars.count) % chars.count] == "#"
                    c.add(r.x + lx, r.y + ly, land ? Px(r: 0.1, g: 0.85, b: 0.15) : Px(r: 0, g: 0.18, b: 0.85))
                } }
            }
        case 3:   // AIR: streaks of wind blowing across, a bright front and a fading tail
            for k in 0..<5 {
                let sp = 5 + 4 * Hash.h(k + 5), ph = Hash.h(k + 50) * 20
                let lane = Double(W) + 6
                let pos = t * sp + ph
                let pass = Int(pos / lane)
                let row = Int(Hash.h(k * 7 + pass * 13) * Double(H)) % max(1, H)
                let x = pos.truncatingRemainder(dividingBy: lane) - 3
                for tail in 0..<3 {
                    let xx = Int(floor(x)) - tail
                    let v = [1.0, 0.45, 0.18][tail]
                    c.add(xx, row, Px(r: 0.7 * v, g: 0.9 * v, b: 1.0 * v))
                }
            }
        default:  // ETHER: space, stars twinkling slowly on a faint violet
            for y in 0..<H { for x in 0..<W {
                let i = y * W + x
                let tw = pow(max(0, sin(t * (0.6 + Hash.h(i) * 1.4) + Hash.h(i + 99) * 6.28)), 6)
                let star = Hash.h(i + 333) < 0.5 ? Px(r: 1, g: 1, b: 1) : Px(r: 0.7, g: 0.45, b: 1)
                c.add(x, y, Px(r: 0.03, g: 0, b: 0.06).plus(star.scaled(tw)))
            } }
        }
    }
}
