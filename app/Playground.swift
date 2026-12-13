// Playground.swift (v2): the PLAYGROUND, a node editor like Fusion's or Max's boxes (Marko, 13.12.2026: "so it's easy to
// combine letters, symbols, transitions and just quickly make your own workflow or light show by combining many elements
// ... I pull the box, I connect it to another box. In between I can put transition, and I can make one circular routine").
// Library on the left (drag a figure onto the canvas, or double click it), boxes on the canvas, a wire from a box's orange
// output to the next box; click the wire's label to choose its transition; a wire back to an earlier box makes a LOOP.
// PLAY starts at the START box (or the selected one) and follows the wires; the box playing glows. Several shows, named,
// duplicated, renamed, deleted; undo / redo; pan (drag the empty canvas), zoom (pinch or the slider).
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct Node: Codable, Identifiable, Equatable {
    var id = UUID()
    var fig: String
    var x: Double
    var y: Double
    var seconds: Double = 0
    var hold: Double = 2
    var text: String? = nil
    var dir: Dir? = nil
    var brightness: Double = 1
    var pulse: Double? = nil       // v4: nil / 0 = steady (optional: shows saved by v2-v3 still load)
    var pulseHz: Double? = nil
    var pulseDepth: Double { get { pulse ?? 0 } set { pulse = newValue } }
    var pulseSpeed: Double { get { pulseHz ?? 0.5 } set { pulseHz = newValue } }
    var e16 = true
    var herc = true
    var figure: Figure? { Figures.byKey[fig] }
}

struct Wire: Codable, Identifiable, Equatable {
    var id = UUID()
    var from: UUID
    var to: UUID
    var trans: Trans = .random
    var speed: Double = 1          // the next box's scroll speed, times this
}

struct Graph: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var nodes: [Node] = []
    var wires: [Wire] = []
    var start: UUID? = nil
    var zoom: Double = 1
    var panX: Double = 0
    var panY: Double = 0
    func node(_ id: UUID) -> Node? { nodes.first { $0.id == id } }
    func reach(from a: UUID, to b: UUID) -> Bool {
        var seen = Set<UUID>(), stack = [a]
        while let n = stack.popLast() {
            if n == b { return true }
            if seen.contains(n) { continue }
            seen.insert(n)
            stack += wires.filter { $0.from == n }.map { $0.to }
        }
        return false
    }
    /// the wires on a circle: the show comes back through them
    func loopWires() -> Set<UUID> { Set(wires.filter { reach(from: $0.to, to: $0.from) }.map { $0.id }) }
}

final class PGState: ObservableObject {
    @Published var selected: Set<UUID> = []
    @Published var wire: UUID?
    @Published var tempFrom: UUID?
    @Published var tempTo: CGPoint = .zero
    var undo: [Graph] = [], redo: [Graph] = []
    var dragStart: [UUID: CGPoint] = [:]
    var dragSnapshot: Graph?
    var panStart: CGPoint?
    var zoomStart: Double?

    func push(_ g: Graph) { undo.append(g); if undo.count > 80 { undo.removeFirst() }; redo = [] }
    func edit(_ show: Show, _ f: (inout Graph) -> Void) {
        guard let i = show.graphIndex else { return }
        push(show.graphs[i])
        f(&show.graphs[i])
    }
    func doUndo(_ show: Show) {
        guard let i = show.graphIndex, let g = undo.popLast() else { return }
        redo.append(show.graphs[i]); show.graphs[i] = g; selected = []; wire = nil
    }
    func doRedo(_ show: Show) {
        guard let i = show.graphIndex, let g = redo.popLast() else { return }
        undo.append(show.graphs[i]); show.graphs[i] = g; selected = []; wire = nil
    }
    func deleteSelection(_ show: Show) {
        guard !selected.isEmpty || wire != nil else { return }
        let sel = selected, w = wire
        edit(show) { g in
            g.nodes.removeAll { sel.contains($0.id) }
            g.wires.removeAll { sel.contains($0.from) || sel.contains($0.to) || $0.id == w }
            if let s = g.start, !g.nodes.contains(where: { $0.id == s }) { g.start = g.nodes.first?.id }
        }
        selected = []; wire = nil
    }
}

enum PG {
    static let W: CGFloat = 176, H: CGFloat = 66
    static func colour(_ group: String) -> Color {
        switch group {
        case "TEXT": return Color(red: 1, green: 0.8, blue: 0.2)
        case "ELEMENTS": return Color(red: 0.3, green: 0.7, blue: 1)
        case "HERCULES SCENES": return Color.cyan
        case "E16 SHOW": return K.accent
        case "ASCII ART": return Color(red: 0.75, green: 0.5, blue: 1)
        default: return Color(red: 1, green: 0.45, blue: 0.6)
        }
    }
    static var groups: [String] { var seen: [String] = []; for f in Figures.all where !seen.contains(f.group) { seen.append(f.group) }; return seen }
}

struct PlaygroundView: View {
    @EnvironmentObject var show: Show
    @StateObject var ui = PGState()
    var body: some View {
        VStack(spacing: 0) {
            PGToolbar(ui: ui)
            Divider().overlay(K.line)
            HStack(spacing: 0) {
                PGLibrary(ui: ui).frame(width: 190)
                Divider().overlay(K.line)
                PGCanvas(ui: ui)
                Divider().overlay(K.line)
                PGInspector(ui: ui).frame(width: 280)
            }
        }
        .onAppear { if show.graphs.isEmpty { show.graphs = [Show.sampleGraph()] }; if show.graphIndex == nil { show.graphID = show.graphs.first?.id } }
    }
}

// MARK: toolbar: the shows, undo, loop, zoom

struct PGToolbar: View {
    @EnvironmentObject var show: Show
    @ObservedObject var ui: PGState
    @State private var askDelete = false
    var body: some View {
        let g = show.graph
        let loops = g.map { !$0.loopWires().isEmpty } ?? false
        HStack(spacing: 10) {
            Menu {
                ForEach(show.graphs) { gr in Button(gr.name) { show.graphID = gr.id; ui.selected = []; ui.wire = nil; ui.undo = []; ui.redo = [] } }
            } label: { Text("SHOWS (\(show.graphs.count))").font(.system(size: 11, weight: .bold)) }
            .frame(width: 110)
            TextField("Name of the show", text: Binding(get: { show.graph?.name ?? "" }, set: { v in if let i = show.graphIndex { show.graphs[i].name = v } }))
                .textFieldStyle(.roundedBorder).font(.system(size: 13, weight: .semibold)).frame(width: 220)
            Button("NEW") {
                var n = Show.sampleGraph(); n.name = "SHOW \(show.graphs.count + 1)"
                show.graphs.append(n); show.graphID = n.id; ui.undo = []; ui.redo = []
            }
            Button("DUPLICATE") {
                guard var c = show.graph else { return }
                c.id = UUID(); c.name += " COPY"
                // new box ids, the wires follow them
                var map: [UUID: UUID] = [:]
                for k in c.nodes.indices { let nid = UUID(); map[c.nodes[k].id] = nid; c.nodes[k].id = nid }
                for k in c.wires.indices { c.wires[k].id = UUID(); c.wires[k].from = map[c.wires[k].from] ?? c.wires[k].from; c.wires[k].to = map[c.wires[k].to] ?? c.wires[k].to }
                c.start = c.start.flatMap { map[$0] }
                show.graphs.append(c); show.graphID = c.id; ui.undo = []; ui.redo = []
            }
            Button("DELETE") { askDelete = true }
                .confirmationDialog("Delete the show \(show.graph?.name ?? "")?", isPresented: $askDelete) {
                    Button("Delete", role: .destructive) {
                        guard let i = show.graphIndex else { return }
                        show.graphs.remove(at: i)
                        if show.graphs.isEmpty { show.graphs = [Show.sampleGraph()] }
                        show.graphID = show.graphs.first?.id; ui.undo = []; ui.redo = []
                    }
                }
            Divider().frame(height: 18)
            Button { ui.doUndo(show) } label: { Image(systemName: "arrow.uturn.backward") }.keyboardShortcut("z", modifiers: .command).help("Undo (⌘Z)")
            Button { ui.doRedo(show) } label: { Image(systemName: "arrow.uturn.forward") }.keyboardShortcut("z", modifiers: [.command, .shift]).help("Redo (⇧⌘Z)")
            if loops {
                Label("LOOP", systemImage: "arrow.triangle.2.circlepath").font(.system(size: 11, weight: .heavy)).foregroundColor(K.go)
            } else {
                Text("NO LOOP: plays once").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
            }
            Spacer()
            Image(systemName: "minus.magnifyingglass").foregroundColor(K.dim)
            Slider(value: Binding(get: { show.graph?.zoom ?? 1 }, set: { v in if let i = show.graphIndex { show.graphs[i].zoom = v } }), in: 0.35...1.6).frame(width: 110)
            Image(systemName: "plus.magnifyingglass").foregroundColor(K.dim)
            Button("FIT") { fit() }
        }
        .controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(K.panel)
    }
    func fit() {
        guard let i = show.graphIndex, !show.graphs[i].nodes.isEmpty else { return }
        let ns = show.graphs[i].nodes
        let minX = ns.map { $0.x }.min()! - 120, minY = ns.map { $0.y }.min()! - 70
        show.graphs[i].zoom = 1
        show.graphs[i].panX = -minX + 20; show.graphs[i].panY = -minY + 20
    }
}

// MARK: the library

struct PGLibrary: View {
    @EnvironmentObject var show: Show
    @ObservedObject var ui: PGState
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Drag a figure onto the canvas, or double click it").font(.system(size: 10)).foregroundColor(K.dim)
                ForEach(PG.groups, id: \.self) { grp in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(grp).font(.system(size: 10, weight: .heavy)).foregroundColor(PG.colour(grp))
                        ForEach(Figures.all.filter { $0.group == grp }) { f in
                            Text(f.name).font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.05)))
                                .overlay(Rectangle().fill(PG.colour(grp)).frame(width: 3), alignment: .leading)
                                .onDrag { NSItemProvider(object: f.key as NSString) }
                                .onTapGesture(count: 2) { add(f.key) }
                        }
                    }
                }
                Text("TRANSITIONS live on the wires: click a wire's label").font(.system(size: 10)).foregroundColor(K.dim).padding(.top, 6)
            }
            .padding(10)
        }
        .background(K.panel)
    }
    func add(_ key: String) {
        guard let g = show.graph else { return }
        let z = max(0.2, g.zoom)
        let x = (360 - g.panX) / z + Double.random(in: -30...30), y = (260 - g.panY) / z + Double.random(in: -30...30)
        let n = Node(fig: key, x: max(100, x), y: max(60, y))
        ui.edit(show) { gr in gr.nodes.append(n); if gr.start == nil { gr.start = n.id } }
        ui.selected = [n.id]; ui.wire = nil
    }
}

// MARK: the canvas

struct WirePath: Shape {
    var a: CGPoint, b: CGPoint
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: a)
        let dx = max(60, abs(b.x - a.x) * 0.5)
        p.addCurve(to: b, control1: CGPoint(x: a.x + dx, y: a.y), control2: CGPoint(x: b.x - dx, y: b.y))
        return p
    }
    static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = max(60, abs(b.x - a.x) * 0.5)
        let c1 = CGPoint(x: a.x + dx, y: a.y), c2 = CGPoint(x: b.x - dx, y: b.y)
        return CGPoint(x: (a.x + 3 * c1.x + 3 * c2.x + b.x) / 8, y: (a.y + 3 * c1.y + 3 * c2.y + b.y) / 8)
    }
}

struct PGCanvas: View {
    @EnvironmentObject var show: Show
    @ObservedObject var ui: PGState
    var body: some View {
        let g = show.graph ?? Graph(name: "")
        let zoom = CGFloat(g.zoom)
        // the empty canvas: drag pans, click deselects, pinch zooms; the world (boxes, wires) lies over it as an overlay, so
        // its 5000 x 3500 never sizes the window (v2 measured: a ZStack let it fill the whole screen)
        Rectangle().fill(K.well)
                .overlay(GridLines(zoom: zoom, pan: CGPoint(x: g.panX, y: g.panY)))
                .contentShape(Rectangle())
                .onTapGesture { ui.selected = []; ui.wire = nil }
                .gesture(DragGesture(minimumDistance: 2)
                    .onChanged { v in
                        guard let i = show.graphIndex else { return }
                        if ui.panStart == nil { ui.panStart = CGPoint(x: show.graphs[i].panX, y: show.graphs[i].panY) }
                        show.graphs[i].panX = Double(ui.panStart!.x + v.translation.width)
                        show.graphs[i].panY = Double(ui.panStart!.y + v.translation.height)
                    }
                    .onEnded { _ in ui.panStart = nil })
                .simultaneousGesture(MagnificationGesture()
                    .onChanged { m in
                        guard let i = show.graphIndex else { return }
                        if ui.zoomStart == nil { ui.zoomStart = show.graphs[i].zoom }
                        show.graphs[i].zoom = min(1.6, max(0.35, ui.zoomStart! * Double(m)))
                    }
                    .onEnded { _ in ui.zoomStart = nil })
            .overlay(alignment: .topLeading) {
                world(g)
                    .scaleEffect(zoom, anchor: .topLeading)
                    .offset(x: CGFloat(g.panX), y: CGFloat(g.panY))
            }
            .overlay(alignment: .topLeading) {
                if g.nodes.isEmpty {
                    Text("Drag figures here from the library on the left").font(.system(size: 13)).foregroundColor(K.dim).padding(30).allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        .contentShape(Rectangle())
        .onDrop(of: [UTType.plainText], isTargeted: nil) { providers, loc in
            guard let p = providers.first else { return false }
            let z = max(0.2, g.zoom), px = g.panX, py = g.panY
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                guard let ns = obj as? NSString else { return }
                let key = ns as String
                guard Figures.byKey[key] != nil else { return }
                DispatchQueue.main.async {
                    let n = Node(fig: key, x: max(100, (Double(loc.x) - px) / z), y: max(50, (Double(loc.y) - py) / z))
                    ui.edit(show) { gr in gr.nodes.append(n); if gr.start == nil { gr.start = n.id } }
                    ui.selected = [n.id]; ui.wire = nil
                }
            }
            return true
        }
        .focusable()
        .onDeleteCommand { ui.deleteSelection(show) }
    }

    @ViewBuilder func world(_ g: Graph) -> some View {
        let loops = g.loopWires()
        let playing = show.playing && show.playingGraph == g.id ? show.nowID : nil
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: 5000, height: 3500)
            ForEach(g.wires) { w in
                if let a = g.node(w.from), let b = g.node(w.to) {
                    let pa = CGPoint(x: a.x + PG.W / 2, y: a.y), pb = CGPoint(x: b.x - PG.W / 2, y: b.y)
                    let loop = loops.contains(w.id), sel = ui.wire == w.id
                    WirePath(a: pa, b: pb)
                        .stroke(sel ? Color.white : (loop ? K.go : Color(white: 0.55)), style: StrokeStyle(lineWidth: sel ? 3.5 : 2.5, lineCap: .round))
                        .allowsHitTesting(false)
                    let m = WirePath.mid(pa, pb)
                    Text((loop ? "⟲ " : "") + w.trans.short)
                        .font(.system(size: 9, weight: .heavy))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(sel ? Color.white : Color(white: 0.22)))
                        .foregroundColor(sel ? .black : (loop ? K.go : .white))
                        .position(m)
                        .onTapGesture { ui.wire = w.id; ui.selected = [] }
                        .help("Click: choose the transition of this wire")
                }
            }
            if let f = ui.tempFrom, let a = g.node(f) {
                WirePath(a: CGPoint(x: a.x + PG.W / 2, y: a.y), b: ui.tempTo)
                    .stroke(K.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .allowsHitTesting(false)
            }
            ForEach(g.nodes) { n in
                NodeBox(n: n, selected: ui.selected.contains(n.id), playing: playing == n.id, start: g.start == n.id)
                    .position(x: n.x, y: n.y)
                    .onTapGesture {
                        if NSEvent.modifierFlags.contains(.shift) {
                            if ui.selected.contains(n.id) { ui.selected.remove(n.id) } else { ui.selected.insert(n.id) }
                        } else { ui.selected = [n.id] }
                        ui.wire = nil
                    }
                    .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("world"))
                        .onChanged { v in
                            guard let i = show.graphIndex else { return }
                            if ui.dragStart.isEmpty {
                                if !ui.selected.contains(n.id) { ui.selected = [n.id]; ui.wire = nil }
                                ui.dragSnapshot = show.graphs[i]
                                for id in ui.selected { if let m = show.graphs[i].node(id) { ui.dragStart[id] = CGPoint(x: m.x, y: m.y) } }
                            }
                            for (id, p) in ui.dragStart {
                                if let k = show.graphs[i].nodes.firstIndex(where: { $0.id == id }) {
                                    show.graphs[i].nodes[k].x = max(100, Double(p.x + v.translation.width))
                                    show.graphs[i].nodes[k].y = max(40, Double(p.y + v.translation.height))
                                }
                            }
                        }
                        .onEnded { _ in
                            if let s = ui.dragSnapshot { ui.push(s) }
                            ui.dragStart = [:]; ui.dragSnapshot = nil
                        })
                // the input (left, grey) and the output (right, orange: drag from it to the next box)
                Circle().fill(Color(white: 0.6)).frame(width: 11, height: 11)
                    .position(x: n.x - PG.W / 2, y: n.y).allowsHitTesting(false)
                Circle().fill(K.accent).frame(width: 15, height: 15)
                    .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
                    .position(x: n.x + PG.W / 2, y: n.y)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("world"))
                        .onChanged { v in ui.tempFrom = n.id; ui.tempTo = v.location }
                        .onEnded { v in
                            ui.tempFrom = nil
                            guard let cur = show.graph else { return }
                            if let t = cur.nodes.first(where: { $0.id != n.id && abs(CGFloat($0.x) - v.location.x) < PG.W / 2 + 10 && abs(CGFloat($0.y) - v.location.y) < PG.H / 2 + 10 }) {
                                ui.edit(show) { gr in
                                    gr.wires.removeAll { $0.from == n.id && $0.to == t.id }
                                    gr.wires.append(Wire(from: n.id, to: t.id))
                                }
                                if let w = show.graph?.wires.last { ui.wire = w.id; ui.selected = [] }
                            }
                        })
                    .help("Drag to the next box to wire them")
            }
        }
        .frame(width: 5000, height: 3500, alignment: .topLeading)
        .coordinateSpace(name: "world")
    }
}

struct GridLines: View {
    let zoom: CGFloat
    let pan: CGPoint
    var body: some View {
        GeometryReader { geo in
            Path { p in
                let step = 40 * zoom
                guard step > 4 else { return }
                var x = pan.x.truncatingRemainder(dividingBy: step); if x < 0 { x += step }
                while x < geo.size.width { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: geo.size.height)); x += step }
                var y = pan.y.truncatingRemainder(dividingBy: step); if y < 0 { y += step }
                while y < geo.size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: geo.size.width, y: y)); y += step }
            }
            .stroke(Color.white.opacity(0.045), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

struct NodeBox: View {
    let n: Node
    let selected: Bool
    let playing: Bool
    let start: Bool
    var body: some View {
        let grp = n.figure?.group ?? ""
        let c = PG.colour(grp)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(Color(white: playing ? 0.24 : 0.16))
            Rectangle().fill(c).frame(width: PG.W, height: 4).clipShape(RoundedRectangle(cornerRadius: 2))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(n.figure?.name ?? n.fig).font(.system(size: 12, weight: .heavy)).lineLimit(1)
                    Spacer(minLength: 2)
                    if start {
                        Text("START").font(.system(size: 8, weight: .heavy)).foregroundColor(.black)
                            .padding(.horizontal, 4).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 3).fill(K.go))
                    }
                }
                Text(grp).font(.system(size: 8, weight: .bold)).foregroundColor(c)
                Text(summary).font(.system(size: 9)).foregroundColor(K.dim).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.top, 10)
        }
        .frame(width: PG.W, height: PG.H)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(playing ? K.accent : (selected ? Color.white : Color.white.opacity(0.12)), lineWidth: playing ? 3 : (selected ? 2 : 1)))
        .shadow(color: playing ? K.accent.opacity(0.9) : Color.black.opacity(0.4), radius: playing ? 14 : 3)
    }
    var summary: String {
        var parts: [String] = [n.seconds == 0 ? "once" : "\(fmt(n.seconds)) s"]
        if n.figure?.takesTrans == true { parts.append("hold \(fmt(n.hold)) s") }
        if let t = n.text, n.fig == "text" { parts.append("\"\(t.prefix(12))\"") }
        if let d = n.dir { parts.append(d.rawValue.lowercased()) }
        if n.brightness < 0.99 { parts.append("\(Int(n.brightness * 100)) %") }
        if n.pulseDepth > 0.01 { parts.append("pulse") }
        if !n.e16 { parts.append("no E16") }
        if !n.herc { parts.append("no Hercules") }
        return parts.joined(separator: " · ")
    }
}

// MARK: the inspector

struct PGInspector: View {
    @EnvironmentObject var show: Show
    @ObservedObject var ui: PGState

    func nb<T>(_ n: Node, _ kp: WritableKeyPath<Node, T>) -> Binding<T> {
        let id = n.id
        return Binding(get: { show.graph?.node(id)?[keyPath: kp] ?? n[keyPath: kp] },
                       set: { v in ui.edit(show) { g in if let k = g.nodes.firstIndex(where: { $0.id == id }) { g.nodes[k][keyPath: kp] = v } } })
    }
    func wb<T>(_ w: Wire, _ kp: WritableKeyPath<Wire, T>) -> Binding<T> {
        let id = w.id
        return Binding(get: { show.graph?.wires.first(where: { $0.id == id })?[keyPath: kp] ?? w[keyPath: kp] },
                       set: { v in ui.edit(show) { g in if let k = g.wires.firstIndex(where: { $0.id == id }) { g.wires[k][keyPath: kp] = v } } })
    }

    var body: some View {
        let g = show.graph
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let g, ui.selected.count == 1, let id = ui.selected.first, let n = g.node(id) {
                    nodePanel(g, n)
                } else if ui.selected.count > 1 {
                    Text("\(ui.selected.count) BOXES").font(.system(size: 15, weight: .heavy))
                    Text("Drag one of them to move them all; shift-click adds or removes a box.").font(.system(size: 11)).foregroundColor(K.dim)
                    Button(role: .destructive) { ui.deleteSelection(show) } label: { Label("DELETE THE BOXES", systemImage: "trash") }
                } else if let g, let wid = ui.wire, let w = g.wires.first(where: { $0.id == wid }) {
                    wirePanel(g, w)
                } else {
                    Text("PLAYGROUND").font(.system(size: 15, weight: .heavy))
                    Text("""
                    • Drag a figure from the library onto the canvas.
                    • Drag from a box's orange dot to the next box: a wire.
                    • Click a wire's label: its transition (scroll, pop, scale, zoom, rotate, random).
                    • Wire the last box back to the first: a LOOP.
                    • PLAY (top) starts at the START box, or at the selected box.
                    • Drag the empty canvas to move around; pinch or the slider to zoom.
                    • Delete key removes the selection; ⌘Z undoes.
                    """).font(.system(size: 11)).foregroundColor(K.dim).fixedSize(horizontal: false, vertical: true)
                    if let g { Text("\(g.nodes.count) boxes · \(g.wires.count) wires").font(.system(size: 11, weight: .bold)) }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(K.panel)
    }

    @ViewBuilder func nodePanel(_ g: Graph, _ n: Node) -> some View {
        let f = n.figure
        Text(f?.name ?? n.fig).font(.system(size: 16, weight: .heavy))
        Text(f?.group ?? "").font(.system(size: 10, weight: .bold)).foregroundColor(PG.colour(f?.group ?? ""))
        Picker("Figure", selection: nb(n, \.fig)) {
            ForEach(Figures.all) { fig in Text("\(fig.name) · \(fig.group.lowercased())").tag(fig.key) }
        }
        if n.fig == "text" {
            Text("TEXT").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
            TextField("The text of this box", text: Binding(get: { show.graph?.node(n.id)?.text ?? show.text },
                                                           set: { v in ui.edit(show) { gr in if let k = gr.nodes.firstIndex(where: { $0.id == n.id }) { gr.nodes[k].text = v } } }))
                .textFieldStyle(.roundedBorder).font(.system(size: 14, weight: .semibold))
        }
        Stepper(value: nb(n, \.seconds), in: 0...600, step: n.seconds < 10 ? 1 : 5) {
            Text("Plays " + (n.seconds == 0 ? "once through" : "\(fmt(n.seconds)) s")).font(.system(size: 12))
        }
        if f?.takesTrans == true {
            Stepper(value: nb(n, \.hold), in: 0...20, step: 0.5) { Text("Holds \(fmt(n.hold)) s between in and out").font(.system(size: 12)) }
        }
        HStack {
            Text("DIRECTION").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
            Picker("", selection: nb(n, \.dir)) {
                Text("show's").tag(Dir?.none); Text("←").tag(Dir?.some(.left)); Text("→").tag(Dir?.some(.right))
                Text("↑").tag(Dir?.some(.up)); Text("↓").tag(Dir?.some(.down))
            }
            .labelsHidden()
        }
        HStack {
            Text("BRIGHTNESS").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
            Slider(value: nb(n, \.brightness), in: 0.05...1)
            Text("\(Int(n.brightness * 100)) %").font(.system(size: 10, design: .monospaced)).frame(width: 36)
        }
        HStack {
            Text("PULSE").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
            Slider(value: nb(n, \.pulseDepth), in: 0...1)
            Text(n.pulseDepth < 0.01 ? "off" : "\(Int(n.pulseDepth * 100)) %").font(.system(size: 10, design: .monospaced)).frame(width: 36)
        }
        if n.pulseDepth > 0.01 {
            HStack {
                Text("PULSE SPEED").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
                Slider(value: nb(n, \.pulseSpeed), in: 0.1...3)
                Text("\(String(format: "%.1f", n.pulseSpeed))/s").font(.system(size: 10, design: .monospaced)).frame(width: 36)
            }
        }
        HStack(spacing: 14) {
            Toggle("E16", isOn: nb(n, \.e16)).toggleStyle(.checkbox)
            Toggle("Hercules", isOn: nb(n, \.herc)).toggleStyle(.checkbox)
        }
        let incoming = g.wires.filter { $0.to == n.id }
        Text(incoming.isEmpty ? "No wire comes in." : "Comes in with: " + incoming.map { $0.trans.short }.joined(separator: ", "))
            .font(.system(size: 11)).foregroundColor(K.dim)
        HStack {
            Button(g.start == n.id ? "IS THE START" : "MAKE IT THE START") { ui.edit(show) { gr in gr.start = n.id } }
                .disabled(g.start == n.id)
            Button { show.playGraph(g.id, from: n.id); UserDefaults.standard.set(true, forKey: "wasPlaying") } label: { Label("PLAY FROM HERE", systemImage: "play.fill") }
        }
        Button(role: .destructive) { ui.deleteSelection(show) } label: { Label("DELETE THE BOX", systemImage: "trash") }
    }

    @ViewBuilder func wirePanel(_ g: Graph, _ w: Wire) -> some View {
        let a = g.node(w.from)?.figure?.name ?? "?", b = g.node(w.to)?.figure?.name ?? "?"
        Text("WIRE").font(.system(size: 16, weight: .heavy))
        Text("\(a) → \(b)").font(.system(size: 12, weight: .semibold))
        if g.loopWires().contains(w.id) { Label("On a loop: the show comes back", systemImage: "arrow.triangle.2.circlepath").font(.system(size: 11, weight: .bold)).foregroundColor(K.go) }
        Text("TRANSITION").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
        Picker("", selection: wb(w, \.trans)) { ForEach(Trans.allCases) { t in Text(t.rawValue).tag(t) } }
            .pickerStyle(.radioGroup).labelsHidden()
        Text("How \(b) comes in and goes out (letters, ASCII art and pictures; the other figures play as they are).")
            .font(.system(size: 10)).foregroundColor(K.dim).fixedSize(horizontal: false, vertical: true)
        HStack {
            Text("SPEED").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
            Slider(value: wb(w, \.speed), in: 0.25...3)
            Text("× \(String(format: "%.2f", w.speed))").font(.system(size: 10, design: .monospaced)).frame(width: 46)
        }
        Button(role: .destructive) { ui.deleteSelection(show) } label: { Label("DELETE THE WIRE", systemImage: "trash") }
    }
}
