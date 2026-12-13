// Pictures.swift: the 22 pictures of PRESENT THE OXI, taken over from OXI_CONTROLLER Sources/E16/Present.swift (Marko,
// 26.10.2026: "choose 22 ASCII art images and just crossfade between each of them with different colors"), the same
// pictures, sweeps, colours and crossfade; plus the E16 screen (128 x 64 OLED) drawn for every figure of LightShow.
import AppKit
import Foundation

struct Picture {
    let name: String
    let rows: [String]          // four strings of four: '#' lit, '.' dark
    var lit: [Bool] { rows.joined().map { $0 == "#" } }
}

enum Present {
    static let pictures: [Picture] = [
        Picture(name: "HEART", rows: [".#.#", "####", "####", ".##."]),
        Picture(name: "SMILE", rows: ["#..#", "....", "#..#", ".##."]),
        Picture(name: "UP", rows: [".##.", "####", ".##.", ".##."]),
        Picture(name: "RIGHT", rows: ["..#.", "####", "####", "..#."]),
        Picture(name: "DOWN", rows: [".##.", ".##.", "####", ".##."]),
        Picture(name: "LEFT", rows: [".#..", "####", "####", ".#.."]),
        Picture(name: "DIAMOND", rows: [".##.", "####", "####", ".##."]),
        Picture(name: "FRAME", rows: ["####", "#..#", "#..#", "####"]),
        Picture(name: "CORE", rows: ["....", ".##.", ".##.", "...."]),
        Picture(name: "CROSS X", rows: ["#..#", ".##.", ".##.", "#..#"]),
        Picture(name: "PLUS", rows: [".#..", "####", ".#..", ".#.."]),
        Picture(name: "CHECKER", rows: ["#.#.", ".#.#", "#.#.", ".#.#"]),
        Picture(name: "SLASH", rows: ["...#", "..#.", ".#..", "#..."]),
        Picture(name: "BACKSLASH", rows: ["#...", ".#..", "..#.", "...#"]),
        Picture(name: "STAIRS", rows: ["#...", "##..", "###.", "####"]),
        Picture(name: "WAVE", rows: ["#...", ".#.#", "..#.", "...."]),
        Picture(name: "CORNERS", rows: ["#..#", "....", "....", "#..#"]),
        Picture(name: "BARS", rows: ["#.#.", "#.#.", "#.#.", "#.#."]),
        Picture(name: "STRIPES", rows: ["####", "....", "####", "...."]),
        Picture(name: "SPIRAL", rows: ["####", "...#", "##.#", "####"]),
        Picture(name: "OM DOT", rows: ["....", ".#..", "....", "..#."]),
        Picture(name: "FULL MOON", rows: ["####", "####", "####", "####"]),
    ]

    enum Sweep: CaseIterable { case left, right, top, bottom, corner, centre, spiral }

    static func delays(_ sweep: Sweep) -> [Double] {
        let spiralOrder = [0, 1, 2, 3, 7, 11, 15, 14, 13, 12, 8, 4, 5, 6, 10, 9]
        return (0..<16).map { i in
            let r = Double(i / 4), c = Double(i % 4)
            switch sweep {
            case .left: return c / 3
            case .right: return (3 - c) / 3
            case .top: return r / 3
            case .bottom: return (3 - r) / 3
            case .corner: return (r + c) / 6
            case .centre: return (abs(r - 1.5) + abs(c - 1.5)) / 3
            case .spiral: return Double(spiralOrder.firstIndex(of: i)!) / 15
            }
        }
    }

    static func wheel(_ h: Double, _ v: Double = 1) -> (Double, Double, Double) {
        let h = h - floor(h)
        let i = Int(h * 6) % 6, f = h * 6 - Double(Int(h * 6)), q = 1 - f
        let (r, g, b): (Double, Double, Double) = [(1, f, 0), (q, 1, 0), (0, 1, f), (0, q, 1), (f, 0, 1), (1, 0, q)][i]
        return (r * v * 127, g * v * 127, b * v * 127)
    }

    static func colour(_ k: Int, _ i: Int) -> (Double, Double, Double) {
        wheel(Double(k) * 0.137 + Double(i / 4 + i % 4) * 0.025)
    }

    static func blend(_ a: Picture, _ ka: Int, _ b: Picture, _ kb: Int, _ sweep: Sweep, _ t: Double) -> [Ring] {
        let d = delays(sweep)
        return (0..<16).map { i in
            let p = max(0, min(1, (t - d[i] * 0.5) / 0.5))
            let s = p * p * (3 - 2 * p)
            let ca = colour(ka, i), cb = colour(kb, i)
            let la = a.lit[i] ? 1.0 : 0.0, lb = b.lit[i] ? 1.0 : 0.0
            let amount = la + (lb - la) * s
            let w = la == 0 ? 1 : (lb == 0 ? 0 : s)
            return Ring(r: Int(ca.0 + (cb.0 - ca.0) * w), g: Int(ca.1 + (cb.1 - ca.1) * w), b: Int(ca.2 + (cb.2 - ca.2) * w), amount: amount)
        }
    }

    /// The show of the E16 remote, as a function of time: picture k comes in for 1.4 s along a sweep, stands 1.6 s breathing.
    static let change = 1.4, hold = 1.6
    static func rings(at t: Double) -> (rings: [Ring], picture: Int) {
        let period = change + hold
        let k = Int(t / period) + 1
        let local = t - Double(k - 1) * period
        let a = pictures[(k - 1) % pictures.count], b = pictures[k % pictures.count]
        let sweep = Sweep.allCases[(k * 3) % Sweep.allCases.count]
        if local < change { return (blend(a, k - 1, b, k, sweep, local / change), k % pictures.count) }
        let f = (local - change) / hold
        let breath = 0.82 + 0.18 * (0.5 + 0.5 * cos(f * 2 * Double.pi))
        let rings = (0..<16).map { i -> Ring in
            let c = colour(k, i)
            return Ring(r: Int(c.0 * breath), g: Int(c.1 * breath), b: Int(c.2 * breath), amount: b.lit[i] ? 1 : 0)
        }
        return (rings, k % pictures.count)
    }

    /// The picture large on the left of the screen, its ASCII art and name on the right (as the remote draws it).
    static func framebuffer(_ p: Picture, _ k: Int) -> [UInt8] {
        OLED.draw { ctx, w, h in
            ctx.setFillColor(gray: 1, alpha: 1)
            for (i, on) in p.lit.enumerated() where on {
                let r = i / 4, c = i % 4
                ctx.fill(CGRect(x: 2 + c * 15, y: h - 2 - (r + 1) * 15, width: 13, height: 13))
            }
            let mono = NSFont.monospacedSystemFont(ofSize: 9, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [.font: mono, .foregroundColor: NSColor.white]
            for (r, row) in p.rows.enumerated() { (row as NSString).draw(at: NSPoint(x: 70, y: h - 12 - r * 10), withAttributes: attrs) }
            let small: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 8, weight: .regular), .foregroundColor: NSColor.white]
            (p.name as NSString).draw(at: NSPoint(x: 66, y: 9), withAttributes: small)
            (String(format: "%02d/%02d", k % pictures.count + 1, pictures.count) as NSString).draw(at: NSPoint(x: 66, y: 0), withAttributes: small)
        }
    }
}

extension E16Message {
    /// OLED FRAMEBUFFER (06 02): 1024 bytes, 128 x 64, "replaces the entire display content".
    static func framebuffer(_ fb: [UInt8]) -> [UInt8] { sysex([0x06, 0x02], fb) }
}

/// The E16's screen: 128 x 64, one bit a pixel, SSD1306 pages (8 rows a byte, bit 0 on top), 1024 bytes.
enum OLED {
    static func draw(_ paint: (CGContext, Int, Int) -> Void) -> [UInt8] {
        let w = 128, h = 64
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        paint(ctx, w, h)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = ctx.data else { return [] }
        let px = data.assumingMemoryBound(to: UInt8.self)
        var out = [UInt8](repeating: 0, count: 1024)
        for page in 0..<8 { for x in 0..<w {
            var byte: UInt8 = 0
            for bit in 0..<8 where px[(page * 8 + bit) * w + x] > 110 { byte |= 1 << UInt8(bit) }
            out[page * w + x] = byte
        } }
        return out
    }

    /// The whole screen lit (true) or dark.
    static func full(_ on: Bool) -> [UInt8] { Array(repeating: on ? 0xFF : 0, count: 1024) }

    /// A sky of stars twinkling and drifting (LightShow's own star screen: OXI's Remote Mode cannot start the E16's saver).
    static func stars(_ t: Double) -> [UInt8] {
        draw { ctx, _, _ in
            ctx.setFillColor(gray: 1, alpha: 1)
            for i in 0..<80 {
                var x = (Hash.h(i) * 128 - t * (1.5 + Hash.h(i + 5) * 5)).truncatingRemainder(dividingBy: 128)
                if x < 0 { x += 128 }
                let y = Hash.h(i + 300) * 64
                let tw = 0.5 + 0.5 * sin(t * (1 + Hash.h(i + 9) * 3) + Double(i))
                guard tw > 0.3 else { continue }
                let s: CGFloat = Hash.h(i + 77) > 0.85 && tw > 0.8 ? 2 : 1
                ctx.fill(CGRect(x: CGFloat(x), y: CGFloat(y), width: s, height: s))
            }
        }
    }

    /// Flying through stars at the speed of light: streaks from the middle outwards.
    static func warp(_ t: Double, speed: Double) -> [UInt8] {
        draw { ctx, _, _ in
            ctx.setStrokeColor(gray: 1, alpha: 1); ctx.setLineWidth(1)
            for i in 0..<70 {
                let sx = (Hash.h(i) - 0.5) * 2, sy = (Hash.h(i + 100) - 0.5) * 2
                let z = max(0.04, 1 - (t * speed * 0.06 + Hash.h(i + 200)).truncatingRemainder(dividingBy: 1))
                let z2 = min(1, z + 0.015 * speed)
                ctx.move(to: CGPoint(x: 64 + sx * 32 / z2, y: 32 + sy * 16 / z2))
                ctx.addLine(to: CGPoint(x: 64 + sx * 32 / z, y: 32 + sy * 16 / z))
            }
            ctx.strokePath()
        }
    }

    /// The sun coming up over the horizon (p 0...1).
    static func sunrise(_ p: Double) -> [UInt8] {
        draw { ctx, w, _ in
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 12, width: w, height: 1))
            let r: CGFloat = 16, cy = CGFloat(-6 + p * 40)
            ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 13, width: w, height: 51))
            ctx.fillEllipse(in: CGRect(x: 64 - r, y: cy - r, width: 2 * r, height: 2 * r))
            ctx.restoreGState()
            if p > 0.4 { for k in 0..<8 {
                let a = Double(k) * Double.pi / 7
                ctx.move(to: CGPoint(x: 64 + cos(a) * 22, y: Double(cy) + sin(a) * 22)); ctx.addLine(to: CGPoint(x: 64 + cos(a) * 30, y: Double(cy) + sin(a) * 30))
            }; ctx.setStrokeColor(gray: 1, alpha: 1); ctx.strokePath() }
        }
    }

    /// A word or a name, as large as it fits, centred.
    static func title(_ text: String, _ sub: String = "") -> [UInt8] {
        draw { _, w, h in
            var size: CGFloat = 30
            var a: [NSAttributedString.Key: Any] = [:]
            while size > 9 {
                a = [.font: NSFont.systemFont(ofSize: size, weight: .heavy), .foregroundColor: NSColor.white]
                if (text as NSString).size(withAttributes: a).width <= CGFloat(w - 4) { break }
                size -= 1
            }
            let sz = (text as NSString).size(withAttributes: a)
            (text as NSString).draw(at: NSPoint(x: (CGFloat(w) - sz.width) / 2, y: (CGFloat(h) - sz.height) / 2 + (sub.isEmpty ? 0 : 6)), withAttributes: a)
            if !sub.isEmpty {
                let s: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .regular), .foregroundColor: NSColor.white]
                let z = (sub as NSString).size(withAttributes: s)
                (sub as NSString).draw(at: NSPoint(x: (CGFloat(w) - z.width) / 2, y: 2), withAttributes: s)
            }
        }
    }

    /// A text in big letters, its left edge at x (pixels; it scrolls by moving x), or its top at y when it runs vertically.
    static func scroll(_ text: String, x: Double, y: Double, vertical: Bool) -> [UInt8] {
        draw { _, w, h in
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 44, weight: .heavy), .foregroundColor: NSColor.white]
            if vertical {
                // one letter under the other
                var yy = CGFloat(h) - CGFloat(y)
                for ch in text {
                    let s = String(ch) as NSString
                    let z = s.size(withAttributes: a)
                    yy -= 46
                    s.draw(at: NSPoint(x: (CGFloat(w) - z.width) / 2, y: yy), withAttributes: a)
                }
            } else {
                let z = (text as NSString).size(withAttributes: a)
                (text as NSString).draw(at: NSPoint(x: CGFloat(x), y: (CGFloat(h) - z.height) / 2), withAttributes: a)
            }
        }
    }

    /// The width in pixels of a text as scroll() draws it.
    static func width(_ text: String) -> Double {
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 44, weight: .heavy)]
        return Double((text as NSString).size(withAttributes: a).width)
    }

    /// ASCII art (several lines, monospaced), as large as fits, moved, scaled and turned like the LEDs' figure.
    static func ascii(_ lines: [String], dx: Double, dy: Double, scale: Double, angle: Double) -> [UInt8] {
        draw { ctx, w, h in
            let n = max(1, lines.count), m = max(1, lines.map { $0.count }.max() ?? 1)
            let size = min(22, min(CGFloat(h - 4) / (CGFloat(n) * 1.18), CGFloat(w - 4) / (CGFloat(m) * 0.61)))
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .bold), .foregroundColor: NSColor.white]
            let lineH = size * 1.18
            let blockW = CGFloat(m) * size * 0.61, blockH = CGFloat(n) * lineH
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(w) / 2 + CGFloat(dx), y: CGFloat(h) / 2 - CGFloat(dy))
            ctx.rotate(by: -CGFloat(angle))
            ctx.scaleBy(x: CGFloat(max(0.001, scale)), y: CGFloat(max(0.001, scale)))
            for (i, line) in lines.enumerated() {
                (line as NSString).draw(at: NSPoint(x: -blockW / 2, y: blockH / 2 - CGFloat(i + 1) * lineH), withAttributes: a)
            }
            ctx.restoreGState()
        }
    }
}
