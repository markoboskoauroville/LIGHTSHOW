// Hercules.swift: the Hercules DJControl Mix Ultra's LEDs over CoreMIDI, the map taken over from MIX_ULTRA_MAPPER
// layouts/hercules-djcontrol-mix-ultra.json (the same addresses tools/lightshow.py used): a note on its status byte with
// velocity 127 lights it, 0 darkens it. 2 decks x 8 pads (pads 1-4 on top, 5-8 under them), 14 buttons, the logo, 2 phones.
import CoreMIDI
import Foundation

enum HercMap {
    static let led: [String: (UInt8, UInt8)] = {
        var m: [String: (UInt8, UInt8)] = ["neural logo": (144, 1), "phones 1": (145, 12), "phones 2": (146, 12)]
        for (deck, st, pst) in [("A", UInt8(145), UInt8(150)), ("B", UInt8(146), UInt8(151))] {
            for (n, note) in [("sync", 5), ("cue", 6), ("play", 7), ("hot cue", 15), ("loop", 16), ("fx", 17), ("neural mix", 18)] {
                m["\(deck) \(n)"] = (st, UInt8(note))
            }
            for i in 1...8 { m["\(deck) pad\(i)"] = (pst, UInt8(47 + i)) }
        }
        return m
    }()
    static let names = led.keys.sorted()
    static let A = (1...8).map { "A pad\($0)" }, B = (1...8).map { "B pad\($0)" }
    static let buttons = ["A sync", "A cue", "A play", "A hot cue", "A loop", "A fx", "A neural mix",
                          "B sync", "B cue", "B play", "B hot cue", "B loop", "B fx", "B neural mix"]

    /// The pad at a cell of the Hercules box: REAL is 8 x 2 (deck A left, deck B right), FOLDED is 4 x 4 (A over B).
    static func pad(col: Int, row: Int, folded: Bool) -> String? {
        if folded {
            guard col >= 0, col < 4, row >= 0, row < 4 else { return nil }
            return row < 2 ? A[row * 4 + col] : B[(row - 2) * 4 + col]
        }
        guard col >= 0, col < 8, row >= 0, row < 2 else { return nil }
        return col < 4 ? A[row * 4 + col] : B[row * 4 + col - 4]
    }
}

final class HercPort {
    private var client = MIDIClientRef()
    private var out = MIDIPortRef()
    private(set) var destination: MIDIEndpointRef = 0
    /// what each LED was last told (nil: unknown)
    private var state: [String: Bool] = [:]

    static func endpoint() -> MIDIEndpointRef? {
        for i in 0..<MIDIGetNumberOfDestinations() {
            let e = MIDIGetDestination(i)
            if E16Port.name(e).lowercased().contains("mix ultra") { return e }
        }
        return nil
    }

    init?() {
        guard let d = HercPort.endpoint() else { return nil }
        destination = d
        MIDIClientCreateWithBlock("LightShow Light Playground (Hercules)" as CFString, &client, nil)
        MIDIOutputPortCreate(client, "out" as CFString, &out)
    }

    private func send(_ msgs: [[UInt8]]) {
        guard !msgs.isEmpty else { return }
        // several complete note messages in one packet (valid MIDI 1.0 packet content)
        let bytes = msgs.flatMap { $0 }
        var buffer = [UInt8](repeating: 0, count: bytes.count + 1024)
        buffer.withUnsafeMutableBytes { raw in
            let list = raw.baseAddress!.assumingMemoryBound(to: MIDIPacketList.self)
            let p = MIDIPacketListInit(list)
            _ = bytes.withUnsafeBufferPointer { MIDIPacketListAdd(list, raw.count, p, 0, bytes.count, $0.baseAddress!) }
            MIDISend(out, destination, list)
        }
    }

    /// Lights exactly these LEDs; only the changes go out, unless `full` (every LED told again).
    @discardableResult
    func show(_ on: Set<String>, full: Bool = false) -> (on: [String], off: [String]) {
        var msgs: [[UInt8]] = [], wentOn: [String] = [], wentOff: [String] = []
        for name in HercMap.names {
            let want = on.contains(name)
            if !full, state[name] == want { continue }
            guard let addr = HercMap.led[name] else { continue }
            msgs.append([addr.0, addr.1, want ? 127 : 0])
            state[name] = want
            if want { wentOn.append(name) } else { wentOff.append(name) }
        }
        send(msgs)
        return (wentOn, wentOff)
    }

    func dark() { show([], full: true) }
}
