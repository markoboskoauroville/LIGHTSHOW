// Api.swift: LightShow from outside. HTTP on 127.0.0.1:8976 (the next free one up to 8990 when taken; the port is written
// to ~/.mantra/lightshow_api.json). JSON in, JSON out. The server part is the one of Application Audio Mixer's Api.swift.
// The command `lightshow` (tools/lightshow) speaks to it.
import Foundation
import AppKit
import Network

final class Api {
    static let shared = Api()
    private var listener: NWListener?
    private(set) var port: UInt16 = 8976
    private let q = DispatchQueue(label: "lightshow.api")

    func start(_ p: UInt16 = 8976) {
        port = p
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: p)!)
        guard let l = try? NWListener(using: params) else { if p < 8990 { start(p + 1) }; return }
        l.stateUpdateHandler = { [weak self] st in
            switch st {
            case .ready:
                let dir = NSString(string: "~/.mantra").expandingTildeInPath
                try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                try? "{\"port\": \(p), \"pid\": \(ProcessInfo.processInfo.processIdentifier)}".write(toFile: dir + "/lightshow_api.json", atomically: true, encoding: .utf8)
            case .failed:
                l.cancel()
                if p < 8990 { self?.start(p + 1) }
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.start(queue: q)
        listener = l
    }

    private func serve(_ c: NWConnection) { c.start(queue: q); read(c, Data()) }

    private func read(_ c: NWConnection, _ have: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self = self else { return }
            var buf = have
            if let d = data { buf.append(d) }
            if let r = self.parse(buf) {
                DispatchQueue.main.async {
                    let (code, body) = self.route(r)
                    let head = "HTTP/1.1 \(code) \(code == 200 ? "OK" : "Error")\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    var out = Data(head.utf8); out.append(body)
                    c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
                }
            } else if err != nil || done || buf.count > (8 << 20) { c.cancel() }
            else { self.read(c, buf) }
        }
    }

    struct Req { var method: String; var path: String; var query: [String: String]; var body: [String: Any] }

    private func parse(_ d: Data) -> Req? {
        guard let split = d.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: d[..<split.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ").map(String.init)
        guard first.count >= 2 else { return nil }
        var h: [String: String] = [:]
        for l in lines.dropFirst() { if let i = l.firstIndex(of: ":") { h[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
        let need = Int(h["content-length"] ?? "0") ?? 0
        let body = d[split.upperBound...]
        if body.count < need { return nil }
        var obj: [String: Any] = [:]
        if need > 0, let j = try? JSONSerialization.jsonObject(with: body.prefix(need)) as? [String: Any] { obj = j }
        let comps = URLComponents(string: first[1])
        var qs: [String: String] = [:]
        for i in comps?.queryItems ?? [] { qs[i.name] = i.value ?? "" }
        return Req(method: first[0].uppercased(), path: comps?.path ?? first[1], query: qs, body: obj)
    }

    private func json(_ o: Any, _ code: Int = 200) -> (Int, Data) {
        (code, (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .prettyPrinted])) ?? Data("{}".utf8))
    }
    private func fail(_ m: String, _ code: Int = 400) -> (Int, Data) { json(["ok": false, "error": m], code) }

    private func itemJSON(_ it: Item) -> [String: Any] {
        ["id": it.id.uuidString, "figure": it.fig, "name": it.name, "checked": it.on, "seconds": it.seconds, "e16": it.e16, "hercules": it.herc,
         "transition": it.trans.rawValue, "hold": it.hold]
    }

    private func status() -> [String: Any] {
        let s = Show.shared
        return ["ok": true, "app": APP_NAME, "version": VERSION, "playing": s.playing, "figure": s.nowName, "t": s.nowT, "length": s.nowLen,
                "status": s.status, "text": s.text, "speed": s.speed, "shuffle": s.shuffle, "link": s.link, "direction": s.dir.rawValue,
                "hercules_folded": s.folded, "brightness": s.brightness, "e16_holder": s.e16Holder,
                "e16": ["on": s.useE16, "connected": s.e16Connected, "place": ["x": s.e16Place.x, "y": s.e16Place.y],
                        "rings": s.previewE16.map { [Int($0.r * 127), Int($0.g * 127), Int($0.b * 127)] }],
                "hercules": ["on": s.useHerc, "connected": s.hercConnected, "place": ["x": s.hercPlace.x, "y": s.hercPlace.y], "lit": s.previewHerc.sorted()],
                "checked": s.items.filter { $0.on }.count, "items": s.items.count]
    }

    private func route(_ r: Req) -> (Int, Data) {
        let s = Show.shared
        switch (r.method, r.path) {
        case ("GET", "/"):
            return json(["ok": true, "routes": [
                "GET /status": "playing, figure, devices, what the LEDs show now",
                "GET /figures": "every figure: key, name, group",
                "GET /playlist": "the playlist items",
                "GET /log?n=100": "what was sent to the devices",
                "POST /play": "{index?: n | id?: uuid} the checked items in order (or shuffled), looping",
                "POST /stop": "every LED dark, the devices given back",
                "POST /next": "the next item",
                "POST /figure": "{name: 'fire' | key, transition?, hold?, seconds?} one figure alone, looping",
                "POST /text": "{text: '...'} the text scrolls across the devices, looping",
                "POST /settings": "{speed?, shuffle?, link?, direction?: LEFT|RIGHT|UP|DOWN, e16?, hercules?, folded?, brightness?, e16_place?: {x,y}, hercules_place?: {x,y}}",
                "POST /check": "{figure: key | all: true|false, checked: bool}",
                "GET /graphs": "the Playground shows (boxes, wires, loop)",
                "POST /graph": "{name?} play a Playground show from its START (no name: the selected one)",
                "POST /graph/from-playlist": "the checked playlist items as a new Playground show",
            ]])
        case ("GET", "/status"): return json(status())
        case ("GET", "/figures"): return json(["ok": true, "figures": Figures.all.map { ["key": $0.key, "name": $0.name, "group": $0.group, "transitions": $0.takesTrans] as [String: Any] }])
        case ("GET", "/playlist"): return json(["ok": true, "items": s.items.map(itemJSON)])
        case ("GET", "/log"):
            let n = Int(r.query["n"] ?? "100") ?? 100
            return json(["ok": true, "log": Show.log.suffix(n).map { ["t": $0.0, "what": $0.1] as [String: Any] }])
        case ("POST", "/play"):
            if let i = (r.body["index"] as? NSNumber)?.intValue, i >= 0, i < s.items.count { s.play(from: s.items[i].id) }
            else if let id = (r.body["id"] as? String).flatMap(UUID.init(uuidString:)) { s.play(from: id) }
            else { s.play() }
            return json(status())
        case ("POST", "/stop"): s.stop(); return json(status())
        case ("POST", "/next"): s.next(); return json(status())
        case ("POST", "/figure"):
            guard let n = r.body["name"] as? String ?? r.body["key"] as? String, let f = Figures.find(n) else { return fail("no such figure; GET /figures") }
            var it = Show.item(f)
            if let t = r.body["transition"] as? String, let tr = Trans.allCases.first(where: { $0.rawValue.lowercased().hasPrefix(t.lowercased()) || "\($0)".lowercased() == t.lowercased() }) { it.trans = tr }
            if let h = (r.body["hold"] as? NSNumber)?.doubleValue { it.hold = h }
            if let sec = (r.body["seconds"] as? NSNumber)?.doubleValue { it.seconds = sec }
            s.playSolo(it)
            return json(status())
        case ("GET", "/graphs"):
            return json(["ok": true, "selected": s.graphID?.uuidString ?? "", "graphs": s.graphs.map { g in
                ["id": g.id.uuidString, "name": g.name, "boxes": g.nodes.map { $0.figure?.name ?? $0.fig }, "wires": g.wires.count, "loop": !g.loopWires().isEmpty] as [String: Any] }])
        case ("POST", "/graph"):
            let n = (r.body["name"] as? String ?? "").uppercased()
            guard let g = n.isEmpty ? s.graph : s.graphs.first(where: { $0.name.uppercased() == n || $0.id.uuidString == n }) else { return fail("no such show; GET /graphs") }
            s.graphID = g.id
            s.playGraph(g.id)
            return json(status())
        case ("POST", "/graph/from-playlist"):
            let id = s.graphFromPlaylist()
            return json(["ok": true, "id": id.uuidString])
        case ("POST", "/text"):
            s.playText(r.body["text"] as? String ?? "")
            return json(status())
        case ("POST", "/settings"):
            let b = r.body
            if let v = (b["speed"] as? NSNumber)?.doubleValue { s.speed = max(0.5, min(30, v)) }
            if let v = b["shuffle"] as? Bool { s.shuffle = v }
            if let v = b["link"] as? Bool { s.link = v }
            if let v = (b["direction"] as? String).flatMap({ Dir(rawValue: $0.uppercased()) }) { s.dir = v }
            if let v = b["e16"] as? Bool { s.useE16 = v }
            if let v = b["hercules"] as? Bool { s.useHerc = v }
            if let v = b["folded"] as? Bool { s.folded = v }
            if let v = (b["brightness"] as? NSNumber)?.doubleValue { s.brightness = max(0.02, min(1, v)) }
            if let p = b["e16_place"] as? [String: Any], let x = (p["x"] as? NSNumber)?.intValue, let y = (p["y"] as? NSNumber)?.intValue { s.e16Place = Place(x: x, y: y) }
            if let p = b["hercules_place"] as? [String: Any], let x = (p["x"] as? NSNumber)?.intValue, let y = (p["y"] as? NSNumber)?.intValue { s.hercPlace = Place(x: x, y: y) }
            return json(status())
        case ("POST", "/check"):
            let on = (r.body["checked"] as? Bool) ?? true
            if let all = r.body["all"] as? Bool { s.checkAll(all) }
            else if let k = r.body["figure"] as? String {
                for i in s.items.indices where s.items[i].fig == k || s.items[i].name == k.uppercased() { s.items[i].on = on }
            }
            return json(["ok": true, "checked": s.items.filter { $0.on }.count])
        default: return fail("unknown route; GET / lists them", 404)
        }
    }
}
