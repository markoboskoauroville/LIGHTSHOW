// Views.swift: the window. Most used on top (PLAY / STOP, the text box), the playlist in the middle, the devices, their
// arrangement and the less used settings on the right and at the bottom.
import SwiftUI
import AppKit

struct MainView: View {
    @EnvironmentObject var show: Show
    @AppStorage("tab") var tab = "playlist"
    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            Divider().overlay(K.line)
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    TextCard()
                    Divider().overlay(K.line)
                    Picker("", selection: $tab) { Text("PLAYLIST").tag("playlist"); Text("PLAYGROUND").tag("playground") }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 300).padding(.vertical, 8)
                    if tab == "playground" { PlaygroundView() } else { PlaylistView() }
                }
                .frame(maxWidth: .infinity)
                if tab != "playground" {
                    Divider().overlay(K.line)
                    SidePanel().frame(width: 410)
                }
            }
        }
        .background(K.bg)
        .preferredColorScheme(.dark)
    }
}

// MARK: top: PLAY, STOP, what plays

struct TopBar: View {
    @EnvironmentObject var show: Show
    @AppStorage("tab") var tab = "playlist"
    var body: some View {
        HStack(spacing: 14) {
            Button {
                // in the Playground: the show on the canvas, from the selected box's START
                if tab == "playground" { show.playGraph(show.graphID) } else { show.play() }
                UserDefaults.standard.set(true, forKey: "wasPlaying")
            } label: {
                Label("PLAY", systemImage: "play.fill").font(.system(size: 15, weight: .bold)).frame(width: 96, height: 30)
            }
            .buttonStyle(.borderedProminent).tint(K.go)
            .accessibilityIdentifier("play")
            Button { show.stop(); UserDefaults.standard.set(false, forKey: "wasPlaying") } label: {
                Label("STOP", systemImage: "stop.fill").font(.system(size: 15, weight: .bold)).frame(width: 96, height: 30)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("stop")
            Button { show.next() } label: { Image(systemName: "forward.end.fill").frame(height: 30) }
                .buttonStyle(.bordered).disabled(!show.playing).help("Next figure")
            VStack(alignment: .leading, spacing: 4) {
                Text(show.playing ? (show.nowName.isEmpty ? "…" : show.nowName) : show.status)
                    .font(.system(size: 17, weight: .heavy)).foregroundColor(show.playing ? K.accent : K.dim).lineLimit(1)
                ProgressView(value: min(show.nowT, show.nowLen), total: max(show.nowLen, 0.01)).tint(K.accent).frame(width: 260)
            }
            Spacer()
            Toggle("Shuffle", isOn: $show.shuffle).toggleStyle(.switch)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(K.panel)
    }
}

// MARK: the text box (Marko, 13.12.2026: "put a text box in the app. I can type anything and then it is going to scroll
// through the devices. Both of them.")

struct TextCard: View {
    @EnvironmentObject var show: Show
    @State private var draft = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Type any text, Enter plays it on the devices", text: $draft)
                    .font(.system(size: 22, weight: .semibold))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { show.playText(draft); UserDefaults.standard.set(true, forKey: "wasPlaying") }
                    .accessibilityIdentifier("text")
                Button { show.playText(draft); UserDefaults.standard.set(true, forKey: "wasPlaying") } label: {
                    Label("PLAY TEXT", systemImage: "text.alignleft").font(.system(size: 13, weight: .bold)).frame(height: 26)
                }
                .buttonStyle(.borderedProminent).tint(K.accent)
            }
            HStack(spacing: 12) {
                Text("SPEED").font(.system(size: 11, weight: .bold)).foregroundColor(K.dim)
                Slider(value: $show.speed, in: 1...20).frame(width: 200)
                Text("\(fmt(show.speed.rounded())) cells/s").font(.system(size: 11, design: .monospaced)).frame(width: 80, alignment: .leading)
                Spacer()
                Text("DIRECTION").font(.system(size: 11, weight: .bold)).foregroundColor(K.dim)
                Picker("", selection: $show.dir) {
                    Text("←").tag(Dir.left); Text("→").tag(Dir.right); Text("↑").tag(Dir.up); Text("↓").tag(Dir.down)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 170)
            }
        }
        .padding(16)
        .onAppear { draft = show.text }
    }
}

// MARK: the playlist

struct PlaylistView: View {
    @EnvironmentObject var show: Show
    @AppStorage("tab") var tab = "playlist"
    var groups: [String] { var seen: [String] = []; for f in Figures.all where !seen.contains(f.group) { seen.append(f.group) }; return seen }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("PLAYLIST").font(.system(size: 13, weight: .heavy))
                Text("\(show.items.filter { $0.on }.count) of \(show.items.count) checked · drag to reorder · right click: duplicate, remove")
                    .font(.system(size: 11)).foregroundColor(K.dim)
                Spacer()
                Button("TO PLAYGROUND") { show.graphFromPlaylist(); tab = "playground" }.controlSize(.small)
                    .help("The checked items as a chain of boxes in the Playground, the last wired back to the first")
                Button("CHECK ALL") { show.checkAll(true) }.controlSize(.small)
                Button("UNCHECK ALL") { show.checkAll(false) }.controlSize(.small)
                Menu("ADD FIGURE") {
                    ForEach(groups, id: \.self) { g in
                        Menu(g) { ForEach(Figures.all.filter { $0.group == g }) { f in Button(f.name) { show.add(f) } } }
                    }
                }
                .controlSize(.small).frame(width: 120)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            List {
                ForEach($show.items) { $it in Row(it: $it) }
                    .onMove { show.move(from: $0, to: $1) }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
    }
}

struct Row: View {
    @Binding var it: Item
    @EnvironmentObject var show: Show
    var body: some View {
        let f = it.figure
        HStack(spacing: 10) {
            Toggle("", isOn: $it.on).toggleStyle(.checkbox).labelsHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text(it.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(f?.group ?? "").font(.system(size: 9, weight: .medium)).foregroundColor(K.dim)
            }
            .frame(width: 150, alignment: .leading)
            Toggle("E16", isOn: $it.e16).toggleStyle(.checkbox).font(.system(size: 11))
            Toggle("HERC", isOn: $it.herc).toggleStyle(.checkbox).font(.system(size: 11))
            if f?.takesTrans == true {
                Picker("", selection: $it.trans) { ForEach(Trans.allCases) { Text($0.rawValue).tag($0) } }
                    .labelsHidden().frame(width: 170).controlSize(.small)
                Stepper(value: $it.hold, in: 0...20, step: 0.5) {
                    Text("hold \(fmt(it.hold)) s").font(.system(size: 11)).frame(width: 62, alignment: .leading)
                }
                .controlSize(.small)
            }
            Spacer(minLength: 4)
            Menu {
                ForEach(PulsePreset.all, id: \.name) { p in Button(p.name) { it.pulse = p.depth; it.pulseHz = p.hz } }
            } label: { Text(PulsePreset.name(it)).font(.system(size: 10, weight: .bold)) }
            .menuStyle(.borderlessButton).frame(width: 92).help("PULSE: the light swells and fades on this figure")
            Stepper(value: $it.seconds, in: 0...600, step: it.seconds < 10 ? 1 : 5) {
                Text(it.seconds == 0 ? "ONCE" : "\(Int(it.seconds)) s").font(.system(size: 11, design: .monospaced)).frame(width: 44, alignment: .trailing)
            }
            .controlSize(.small)
            .help("How long it plays; ONCE = once through")
            Button { show.playSolo(it); UserDefaults.standard.set(true, forKey: "wasPlaying") } label: { Image(systemName: "play.circle.fill").font(.system(size: 16)) }
                .buttonStyle(.borderless).help("Play this one alone, looping")
        }
        .padding(.vertical, 2)
        .listRowBackground(show.nowID == it.id ? K.accent.opacity(0.22) : Color.clear)
        .contextMenu {
            Button("Duplicate") { show.duplicate(it.id) }
            Button("Remove from the playlist") { show.remove(it.id) }
        }
    }
}

/// v4: the pulse choices of a playlist row (the Playground has sliders).
struct PulsePreset {
    let name: String, depth: Double?, hz: Double?
    static let all = [PulsePreset(name: "STEADY", depth: nil, hz: nil), PulsePreset(name: "PULSE GENTLE", depth: 0.35, hz: 0.3),
                      PulsePreset(name: "PULSE BREATH", depth: 0.65, hz: 0.25), PulsePreset(name: "PULSE DEEP", depth: 0.95, hz: 0.5),
                      PulsePreset(name: "PULSE FAST", depth: 0.7, hz: 1.6)]
    static func name(_ it: Item) -> String {
        guard let d = it.pulse, d > 0.01 else { return "STEADY" }
        return all.first { $0.depth == d && $0.hz == it.pulseHz }?.name ?? "PULSE"
    }
}

// MARK: the right side: devices, link, arrangement, settings

struct SidePanel: View {
    @EnvironmentObject var show: Show
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Block("DEVICES") {
                    DeviceRow(dev: .e16, connected: show.e16Connected, on: $show.useE16)
                    DeviceRow(dev: .herc, connected: show.hercConnected, on: $show.useHerc)
                    if !show.e16Holder.isEmpty {
                        Text("E16: " + show.e16Holder).font(.system(size: 10)).foregroundColor(K.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Block("LINK DEVICES") {
                    Toggle(isOn: $show.link) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Link devices").font(.system(size: 13, weight: .semibold))
                            Text(show.link ? "One canvas: drag the boxes where the devices stand" : "Each device plays the figure on its own")
                                .font(.system(size: 10)).foregroundColor(K.dim)
                        }
                    }
                    .toggleStyle(.switch)
                    ArrangeView()
                    HStack {
                        Text("HERCULES PADS").font(.system(size: 10, weight: .bold)).foregroundColor(K.dim)
                        Picker("", selection: $show.folded) { Text("8 × 2 as they are").tag(false); Text("Folded 4 × 4").tag(true) }
                            .pickerStyle(.segmented).labelsHidden()
                    }
                }
                Block("HERCULES LIGHT") {
                    Toggle(isOn: $show.hercLevels) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Brightness by velocity").font(.system(size: 13, weight: .semibold))
                            Text("Pads at levels instead of on / off, if they take them").font(.system(size: 10)).foregroundColor(K.dim)
                        }
                    }
                    .toggleStyle(.switch)
                    HStack {
                        Button(show.probing ? "PROBING…" : "PROBE LEVELS") { show.probeHerc() }.controlSize(.small).disabled(show.probing)
                        Text("Pads at 4, 16, 40, 80, 127: brighter each second = levels work").font(.system(size: 10)).foregroundColor(K.dim)
                    }
                }
                Block("MASTER BRIGHTNESS") {
                    HStack {
                        Image(systemName: "sun.min").foregroundColor(K.dim)
                        Slider(value: $show.brightness, in: 0.02...1)
                        Image(systemName: "sun.max").foregroundColor(K.dim)
                        Text("\(Int(show.brightness * 100)) %").font(.system(size: 11, design: .monospaced)).frame(width: 44)
                    }
                }
                Block("") {
                    HStack {
                        Text("v\(VERSION) · API 127.0.0.1:\(String(Api.shared.port))").font(.system(size: 10)).foregroundColor(K.dim)
                        Spacer()
                        Button("Check for updates") { Updater.checkAtStart(delay: 0, manual: true) }.controlSize(.small)
                    }
                }
            }
            .padding(16)
        }
        .background(K.panel)
    }
}

struct Block<C: View>: View {
    let title: String
    let content: C
    init(_ t: String, @ViewBuilder content: () -> C) { title = t; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).font(.system(size: 11, weight: .heavy)).foregroundColor(K.dim) }
            content
        }
    }
}

struct DeviceRow: View {
    let dev: Dev
    let connected: Bool
    @Binding var on: Bool
    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(connected ? K.go : Color.red.opacity(0.7)).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(dev.title).font(.system(size: 13, weight: .semibold))
                Text(connected ? "connected" : "not connected").font(.system(size: 10)).foregroundColor(K.dim)
            }
            Spacer()
            Toggle("", isOn: $on).toggleStyle(.switch).labelsHidden()
        }
    }
}

// MARK: the arrangement (Marko, 13.12.2026: "like two monitors. I can just drag them in any direction. So left, right, up,
// down ... and then they are working as one device"), as macOS Displays → Arrange: drag a box, it snaps edge to edge.

struct ArrangeView: View {
    @EnvironmentObject var show: Show
    @State private var dragging: Dev?
    @State private var off: CGSize = .zero
    let cell: CGFloat = 22
    let area = CGSize(width: 376, height: 230)

    func place(_ d: Dev) -> Place { d == .e16 ? show.e16Place : show.hercPlace }

    var body: some View {
        let devs: [Dev] = [.e16, .herc]
        // where the two boxes sit when nothing is dragged; the drawing is centred on them
        let rects: [Dev: (Int, Int, Int, Int)] = show.link
            ? Dictionary(uniqueKeysWithValues: devs.map { d -> (Dev, (Int, Int, Int, Int)) in let p = place(d), s = show.size(d); return (d, (p.x, p.y, s.0, s.1)) })
            : [.e16: (0, 0, 4, 4), .herc: (5, show.folded ? 0 : 1, show.size(.herc).0, show.size(.herc).1)]
        let minX = rects.values.map { $0.0 }.min() ?? 0, maxX = rects.values.map { $0.0 + $0.2 }.max() ?? 1
        let minY = rects.values.map { $0.1 }.min() ?? 0, maxY = rects.values.map { $0.1 + $0.3 }.max() ?? 1
        let ox = (area.width - CGFloat(maxX - minX) * cell) / 2 - CGFloat(minX) * cell
        let oy = (area.height - CGFloat(maxY - minY) * cell) / 2 - CGFloat(minY) * cell
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(K.well)
            ForEach(devs) { d in
                let r = rects[d]!
                let moving = dragging == d
                DeviceBox(dev: d, w: r.2, h: r.3, cell: cell, active: d == .e16 ? show.useE16 : show.useHerc)
                    .offset(x: ox + CGFloat(r.0) * cell + (moving ? off.width : 0), y: oy + CGFloat(r.1) * cell + (moving ? off.height : 0))
                    .gesture(DragGesture(minimumDistance: 2)
                        .onChanged { g in guard show.link else { return }; dragging = d; off = g.translation }
                        .onEnded { g in
                            guard show.link else { return }
                            drop(d, dx: Int((g.translation.width / cell).rounded()), dy: Int((g.translation.height / cell).rounded()))
                            dragging = nil; off = .zero
                        })
            }
        }
        .frame(width: area.width, height: area.height)
        .clipped()
        .opacity(show.link ? 1 : 0.6)
    }

    /// Snaps the dragged box to the nearest side of the other one, touching it, sliding along that side as dragged.
    func drop(_ d: Dev, dx: Int, dy: Int) {
        let p = place(d), s = show.size(d)
        let o: Dev = d == .e16 ? .herc : .e16
        let op = place(o), os = show.size(o)
        var x = p.x + dx, y = p.y + dy
        let cxd = Double(x) + Double(s.0) / 2 - (Double(op.x) + Double(os.0) / 2)
        let cyd = Double(y) + Double(s.1) / 2 - (Double(op.y) + Double(os.1) / 2)
        if abs(cxd) / (Double(s.0 + os.0) / 2) >= abs(cyd) / (Double(s.1 + os.1) / 2) {
            x = cxd >= 0 ? op.x + os.0 : op.x - s.0
            y = min(max(y, op.y - s.1 + 1), op.y + os.1 - 1)
        } else {
            y = cyd >= 0 ? op.y + os.1 : op.y - s.1
            x = min(max(x, op.x - s.0 + 1), op.x + os.0 - 1)
        }
        if d == .e16 { show.e16Place = Place(x: x, y: y) } else { show.hercPlace = Place(x: x, y: y) }
    }
}

/// A device drawn at its LED grid, its LEDs lit as they are now.
struct DeviceBox: View {
    @EnvironmentObject var show: Show
    let dev: Dev
    let w: Int, h: Int
    let cell: CGFloat
    let active: Bool
    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.17))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(dev == .e16 ? K.accent : Color.cyan, lineWidth: 1.5))
            ForEach(0..<(w * h), id: \.self) { i in
                let col = i % w, row = i / w
                Circle().fill(colour(col, row)).frame(width: cell * 0.62, height: cell * 0.62)
                    .offset(x: CGFloat(col) * cell + cell * 0.19, y: CGFloat(row) * cell + cell * 0.19)
            }
            Text(dev == .e16 ? "E16" : "HERCULES").font(.system(size: 8, weight: .heavy)).foregroundColor(.white.opacity(0.8))
                .offset(x: 2, y: CGFloat(h) * cell + 1)
        }
        .frame(width: CGFloat(w) * cell, height: CGFloat(h) * cell, alignment: .topLeading)
        .opacity(active ? 1 : 0.35)
        .contentShape(Rectangle())
    }
    func colour(_ col: Int, _ row: Int) -> Color {
        if dev == .e16 {
            let i = row * 4 + col
            guard i < show.previewE16.count else { return .black }
            let p = show.previewE16[i]
            if p.level < 0.01 { return Color(white: 0.08) }
            let k = 1 / max(0.25, p.level)                 // the preview shows the colour, not the dimming
            return Color(red: min(1, p.r * k), green: min(1, p.g * k), blue: min(1, p.b * k))
        }
        guard let name = HercMap.pad(col: col, row: row, folded: show.folded) else { return .black }
        return show.previewHerc.contains(name) ? Color(red: 0.4, green: 0.85, blue: 1) : Color(white: 0.08)
    }
}
