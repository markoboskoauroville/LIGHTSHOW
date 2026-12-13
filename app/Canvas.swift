// Canvas.swift: the one canvas every figure draws on. With LINK DEVICES on, the devices sit in it where Marko dragged them
// (Marko, 13.12.2026: "like two monitors ... I can just drag them in any direction ... scrolling is happening on one and
// continue to other"); with it off, each device is a canvas of its own. A cell is one LED: one ring of the E16 (4 x 4),
// one pad of the Hercules (8 x 2 as it is, or folded 4 x 4: deck A over deck B).
import Foundation

struct Px: Equatable {
    var r: Double, g: Double, b: Double
    static let off = Px(r: 0, g: 0, b: 0)
    var level: Double { max(r, g, b) }
    func scaled(_ k: Double) -> Px { Px(r: r * k, g: g * k, b: b * k) }
    func plus(_ o: Px) -> Px { Px(r: min(1, r + o.r), g: min(1, g + o.g), b: min(1, b + o.b)) }
    static func hue(_ h: Double, _ v: Double = 1) -> Px {
        let h = h - floor(h)
        let i = Int(h * 6) % 6, f = h * 6 - floor(h * 6), q = 1 - f
        let c: (Double, Double, Double) = [(1, f, 0), (q, 1, 0), (0, 1, f), (0, q, 1), (f, 0, 1), (1, 0, q)][i]
        return Px(r: c.0 * v, g: c.1 * v, b: c.2 * v)
    }
    /// The colour letters of the drawings: r o y g c b p m w n(brown); '#' the figure's own hue; '.' or ' ' dark.
    static func code(_ ch: Character, hue: Double) -> Px? {
        switch ch {
        case ".", " ": return nil
        case "r": return Px(r: 1, g: 0.05, b: 0.05)
        case "o": return Px(r: 1, g: 0.4, b: 0)
        case "y": return Px(r: 1, g: 0.85, b: 0)
        case "g": return Px(r: 0.1, g: 0.9, b: 0.15)
        case "c": return Px(r: 0, g: 0.85, b: 0.9)
        case "b": return Px(r: 0.05, g: 0.25, b: 1)
        case "p": return Px(r: 0.6, g: 0.1, b: 1)
        case "m": return Px(r: 1, g: 0.1, b: 0.7)
        case "w": return Px(r: 1, g: 1, b: 1)
        case "n": return Px(r: 0.55, g: 0.25, b: 0.05)
        default: return Px.hue(hue)
        }
    }
}

struct Canvas {
    let width: Int, height: Int
    var px: [Px]
    init(_ w: Int, _ h: Int) { width = max(1, w); height = max(1, h); px = Array(repeating: .off, count: max(1, w) * max(1, h)) }
    subscript(x: Int, y: Int) -> Px {
        get { x >= 0 && x < width && y >= 0 && y < height ? px[y * width + x] : .off }
        set { if x >= 0 && x < width && y >= 0 && y < height { px[y * width + x] = newValue } }
    }
    mutating func add(_ x: Int, _ y: Int, _ p: Px) { self[x, y] = self[x, y].plus(p) }
}

enum Dev: String, Codable, CaseIterable, Identifiable {
    case e16 = "E16", herc = "HERCULES"
    var id: String { rawValue }
    var title: String { self == .e16 ? "OXI E16" : "Hercules DJControl Mix Ultra" }
}

/// Where a device's top-left cell sits in the arrangement (cells).
struct Place: Codable, Equatable { var x: Int; var y: Int }

struct Rect: Equatable {
    let dev: Dev
    let x: Int, y: Int, w: Int, h: Int
    func contains(_ cx: Int, _ cy: Int) -> Bool { cx >= x && cx < x + w && cy >= y && cy < y + h }
    var cx: Double { Double(x) + Double(w) / 2 }
    var cy: Double { Double(y) + Double(h) / 2 }
}

enum Dir: String, Codable, CaseIterable, Identifiable {
    case left = "LEFT", right = "RIGHT", up = "UP", down = "DOWN"
    var id: String { rawValue }
    var vertical: Bool { self == .up || self == .down }
}

/// What a figure draws on: the canvas size, the devices in it, and the show's settings.
struct Stage {
    let width: Int, height: Int
    let rects: [Rect]
    let dir: Dir
    let speed: Double          // cells a second for scrolling
    let text: String
    let hold: Double
    let folded: Bool
    var travel: Double { Double(dir.vertical ? height : width) + 4 }
}

enum Hash {
    static func h(_ i: Int) -> Double { let v = sin(Double(i) * 12.9898 + 78.233) * 43758.5453; return v - floor(v) }
}

// MARK: the letters: 4 rows, 1 to 4 columns, drawn for the LEDs

enum PixelFont {
    static let glyphs: [Character: [String]] = [
        "A": [".#.", "#.#", "###", "#.#"], "B": ["##.", "###", "#.#", "###"], "C": ["###", "#..", "#..", "###"],
        "D": ["##.", "#.#", "#.#", "##."], "E": ["###", "##.", "#..", "###"], "F": ["###", "##.", "#..", "#.."],
        "G": ["###", "#..", "#.#", "###"], "H": ["#.#", "###", "#.#", "#.#"], "I": ["###", ".#.", ".#.", "###"],
        "J": ["..#", "..#", "#.#", "###"], "K": ["#.#", "##.", "#.#", "#.#"], "L": ["#..", "#..", "#..", "###"],
        "M": ["#..#", "####", "#..#", "#..#"], "N": ["#..#", "##.#", "#.##", "#..#"], "O": ["###", "#.#", "#.#", "###"],
        "P": ["###", "#.#", "###", "#.."], "Q": ["###.", "#.#.", "###.", "..##"], "R": ["##.", "#.#", "##.", "#.#"],
        "S": [".##", "#..", "..#", "##."], "T": ["###", ".#.", ".#.", ".#."], "U": ["#.#", "#.#", "#.#", "###"],
        "V": ["#.#", "#.#", "#.#", ".#."], "W": ["#..#", "#..#", "####", "#..#"], "X": ["#..#", ".##.", ".##.", "#..#"],
        "Y": ["#.#", "#.#", ".#.", ".#."], "Z": ["###", "..#", "#..", "###"],
        "0": ["###", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", "###"], "2": ["##.", "..#", ".#.", "###"],
        "3": ["###", ".##", "..#", "###"], "4": ["#.#", "#.#", "###", "..#"], "5": ["###", "##.", "..#", "##."],
        "6": ["#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#."], "8": ["###", "###", "#.#", "###"],
        "9": ["###", "#.#", "###", "..#"], "!": ["#", "#", ".", "#"], "?": ["##.", "..#", ".#.", ".#."],
        ".": [".", ".", ".", "#"], ",": [".", ".", "#", "#"], "-": ["...", "###", "...", "..."], "+": [".#.", "###", ".#.", "..."],
        ":": [".", "#", ".", "#"], "'": ["#", "#", ".", "."], "/": ["..#", ".#.", ".#.", "#.."], "=": ["...", "###", "...", "###"],
        "*": ["#.#", ".#.", "#.#", "..."], "<": ["..#", ".#.", "..#", "..."], ">": ["#..", ".#.", "#..", "..."],
        " ": ["..", "..", "..", ".."],
    ]
    /// A character as the LEDs show it: accents dropped (Č → C), anything unknown a '?'.
    static func glyph(_ c: Character) -> [String] {
        let upS = String(c).uppercased()
        if upS.count == 1, let u = upS.first, let g = glyphs[u] { return g }
        let plain = upS.folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "Đ", with: "D")
        if let f = plain.first, let g = glyphs[f] { return g }
        return glyphs["?"]!
    }
    static func cells(_ c: Character, hue: Double) -> [[Px?]] {
        glyph(c).map { row in row.map { $0 == "#" ? Px.hue(hue) : nil } }
    }
}

// MARK: the figures that are a drawing: Present's 22 pictures and the ASCII-art collection

struct Icon {
    let name: String
    let rows: [String]       // 4 x 4, colour letters (Px.code)
    let ascii: [String]      // the art for the E16's screen
    let hue: Double
    func cells() -> [[Px?]] { rows.map { row in row.map { Px.code($0, hue: hue) } } }
}

enum Icons {
    /// Marko, 13.12.2026: "Add to the collection most famous ASCII art figures." Drawn here, small, for the LEDs (4 x 4
    /// colour) and in classic ASCII art for the E16's screen; generic shapes, no copied characters.
    static let art: [Icon] = [
        Icon(name: "STAR", rows: [".yy.", "yyyy", ".yy.", "y..y"], ascii: ["    .    ", "   / \\   ", "--'   '--", " '.   .' ", " /  .  \\ ", "/.'   '.\\"], hue: 0.15),
        Icon(name: "MUSIC NOTE", rows: ["..cc", "..c.", "ccc.", "ccc."], ascii: ["   |\\ ", "   | \\", "   |  ", " __|  ", "(__)  "], hue: 0.5),
        Icon(name: "SUN", rows: ["y.y.", ".yyy", "yyy.", ".y.y"], ascii: ["  \\ | /  ", "   .-.   ", "-- ( ) --", "   '-'   ", "  / | \\  "], hue: 0.13),
        Icon(name: "MOON", rows: [".ww.", "w...", "w...", ".ww."], ascii: ["  _.._ ", " / .-' ", "| (    ", " \\ '-. ", "  '--' "], hue: 0.6),
        Icon(name: "CAT", rows: ["o..o", "oooo", "o.o.", ".oo."], ascii: [" /\\_/\\ ", "( o.o )", " > ^ < "], hue: 0.08),
        Icon(name: "SKULL", rows: ["wwww", "w..w", "wwww", "w.w."], ascii: ["  ___  ", " /   \\ ", "| o o |", " \\ ^ / ", "  |||  "], hue: 0),
        Icon(name: "HOUSE", rows: [".rr.", "rrrr", "y..y", "y.yy"], ascii: ["   /\\   ", "  /  \\  ", " /____\\ ", " | [] | ", " |____| "], hue: 0),
        Icon(name: "TREE", rows: [".gg.", "gggg", ".gg.", ".nn."], ascii: ["   *   ", "  /_\\  ", " /___\\ ", "/_____\\", "  |_|  "], hue: 0.33),
        Icon(name: "FLOWER", rows: [".mm.", "myym", ".mm.", ".g.."], ascii: [" _ _ ", "(_X_)", " (_) ", "  |  ", " \\|/ "], hue: 0.9),
        Icon(name: "LIGHTNING", rows: ["..yy", ".yy.", "yyy.", "y..."], ascii: ["   __", "  / /", " / /_", "/_  /", "  //", " /  "], hue: 0.15),
        Icon(name: "CHECK MARK", rows: ["...g", "..g.", "g.g.", ".g.."], ascii: ["      /", "     / ", "\\   /  ", " \\ /   ", "  V    "], hue: 0.33),
        Icon(name: "SAILBOAT", rows: ["..w.", ".ww.", "nnnn", ".bb."], ascii: ["   |\\   ", "   | \\  ", "   |__\\ ", " __|____", " \\_____/", "~~~~~~~~"], hue: 0.6),
        Icon(name: "KEY", rows: ["yy..", "yyyy", "yy.y", "...."], ascii: [" .-.      ", "(   )====.", " '-'    |'"], hue: 0.15),
        Icon(name: "UMBRELLA", rows: [".pp.", "pppp", "..w.", ".ww."], ascii: ["  .-~~-.  ", " /______\\ ", "    |     ", "    |     ", "   _/     "], hue: 0.75),
        Icon(name: "GHOST", rows: [".ww.", "w.ww", "wwww", "w.w."], ascii: ["  .-.  ", " (o o) ", " | O | ", " |   | ", " '~~~' "], hue: 0),
        Icon(name: "CUP OF TEA", rows: ["..w.", ".w..", "oooo", ".oo."], ascii: ["  ( (  ", "   ) ) ", "........", "|      |]", "\\      / ", " '----'  "], hue: 0.08),
        Icon(name: "ROCKET", rows: [".ww.", ".ww.", "wwww", "r..r"], ascii: ["   /\\   ", "  |  |  ", "  |()|  ", " /|  |\\ ", "/_|__|_\\", "  /\\/\\  "], hue: 0),
        Icon(name: "FISH", rows: ["....", "cc.c", "cccc", "...."], ascii: ["   ,    ", "><(((('>", "   `    "], hue: 0.5),
        Icon(name: "SNOWFLAKE", rows: ["w..w", ".ww.", ".ww.", "w..w"], ascii: ["  \\ | /  ", "-- * * --", "  / | \\  "], hue: 0.55),
        Icon(name: "PEACE HAND", rows: [".w.w", ".w.w", "wwww", ".ww."], ascii: ["  _  _ ", " | || |", " | || |", "_|    |", "\\_____/"], hue: 0),
    ]

    static func fromPicture(_ p: Picture, _ k: Int) -> Icon {
        Icon(name: p.name, rows: p.rows, ascii: p.rows.map { row in row.map { c -> String in c == "#" ? "#" : "." }.joined(separator: " ") },
             hue: Double(k) * 0.137)
    }
    static let pictures: [Icon] = Present.pictures.enumerated().map { fromPicture($0.element, $0.offset + 1) }
}

// MARK: transitions (Marko, 13.12.2026: "scrolling in, stop to see it and scroll out ... pop in, or they can scale, scale in
// and then scale more, or scale in and out, zoom in out. And then rotate ... Rotate in, rotate out.")

enum Trans: String, Codable, CaseIterable, Identifiable {
    case random = "RANDOM", scroll = "SCROLL IN / OUT", pop = "POP IN / OUT", zoomThrough = "SCALE IN, SCALE MORE",
         zoomInOut = "ZOOM IN / OUT", rotate = "ROTATE IN / OUT"
    var id: String { rawValue }
    static let real: [Trans] = [.scroll, .pop, .zoomThrough, .zoomInOut, .rotate]
    var short: String {
        switch self { case .random: return "RANDOM"; case .scroll: return "SCROLL"; case .pop: return "POP"; case .zoomThrough: return "SCALE MORE"; case .zoomInOut: return "ZOOM"; case .rotate: return "ROTATE" }
    }
    func resolved(_ seed: Int) -> Trans { self == .random ? Trans.real[Int(Hash.h(seed) * 997) % Trans.real.count] : self }
    func inTime(_ st: Stage) -> Double {
        switch self { case .scroll: return st.travel / max(0.5, st.speed); case .pop: return 0.25; case .rotate: return 0.9; default: return 0.7 }
    }
    func outTime(_ st: Stage) -> Double {
        switch self { case .scroll: return st.travel / max(0.5, st.speed); case .pop: return 0.2; case .rotate: return 0.9; default: return 0.7 }
    }
    /// One cycle: in, hold, out, a short dark gap.
    func cycle(_ st: Stage, hold: Double) -> Double { inTime(st) + max(0, hold) + outTime(st) + 0.25 }

    /// Where the figure is at time tau of its cycle.
    func pose(_ tau: Double, _ st: Stage, hold: Double) -> Pose {
        let ti = inTime(st), to = outTime(st)
        func ease(_ p: Double) -> Double { let p = max(0, min(1, p)); return p * p * (3 - 2 * p) }
        var pose = Pose()
        let travel = st.travel
        let sign: Double = (st.dir == .left || st.dir == .up) ? 1 : -1
        func shift(_ d: Double) { if st.dir.vertical { pose.dy = d * sign } else { pose.dx = d * sign } }
        if tau < ti {
            let p = tau / ti
            switch self {
            case .scroll: shift(travel * (1 - p))
            case .pop: pose.scale = p < 0.5 ? 1.35 : 1
            case .zoomThrough, .zoomInOut: pose.scale = ease(p)
            case .rotate: pose.scale = ease(p); pose.angle = (1 - ease(p)) * 2 * Double.pi
            case .random: break
            }
        } else if tau < ti + hold {
            // standing
        } else if tau < ti + hold + to {
            let p = (tau - ti - hold) / to
            switch self {
            case .scroll: shift(-travel * p)
            case .pop: if p < 0.4 { pose.scale = 0.6 } else { pose.visible = false }
            case .zoomThrough: pose.scale = 1 + 5 * p * p
            case .zoomInOut: pose.scale = 1 - ease(p)
            case .rotate: pose.scale = 1 - ease(p); pose.angle = -ease(p) * 2 * Double.pi
            case .random: break
            }
        } else { pose.visible = false }
        if pose.scale < 0.04 { pose.visible = false }
        return pose
    }
}

struct Pose { var dx = 0.0, dy = 0.0, scale = 1.0, angle = 0.0, visible = true }

enum Sprite {
    /// Draws `cells` (rows of colours) once in every device of the stage, centred on it, moved/scaled/turned by pose;
    /// each LED takes the average of 9 samples, so a turn or a scale shows as soft edges where the E16 has colour.
    static func draw(_ cells: [[Px?]], into c: inout Canvas, stage: Stage, pose: Pose) {
        guard pose.visible, !cells.isEmpty else { return }
        let sh = Double(cells.count), sw = Double(cells.map { $0.count }.max() ?? 1)
        let ca = cos(pose.angle), sa = sin(pose.angle)
        for r in stage.rects {
            let fit = min(1, Double(r.h) / sh, Double(r.w) / sw)
            let k = fit * pose.scale
            guard k > 0.01 else { continue }
            let cx = r.cx + pose.dx, cy = r.cy + pose.dy
            for y in 0..<c.height { for x in 0..<c.width {
                var acc = Px.off, hits = 0.0
                for j in 0..<3 { for i in 0..<3 {
                    let px = Double(x) + (Double(i) + 0.5) / 3 - cx, py = Double(y) + (Double(j) + 0.5) / 3 - cy
                    let u = (px * ca + py * sa) / k + sw / 2, v = (-px * sa + py * ca) / k + sh / 2
                    guard u >= 0, v >= 0, u < sw, v < sh else { continue }
                    let row = cells[Int(v)]
                    let col = Int(u)
                    if col < row.count, let p = row[col] { acc = Px(r: acc.r + p.r, g: acc.g + p.g, b: acc.b + p.b); hits += 1 }
                } }
                if hits > 0 { c.add(x, y, acc.scaled(1 / 9)) }
            } }
        }
    }
}
