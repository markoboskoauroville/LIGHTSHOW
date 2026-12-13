// make_icon.swift: the icon, drawn at every build (on GitHub): two LED grids side by side, the E16's 4 x 4 in colour and the
// Hercules pads, with the version under them (version-visible.md). swift make_icon.swift <version>
import AppKit
let v = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "?"
let S = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
NSColor(calibratedRed: 0.07, green: 0.075, blue: 0.09, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: 944, height: 944), xRadius: 200, yRadius: 200).fill()
func hue(_ h: Double) -> NSColor { NSColor(calibratedHue: CGFloat(h - floor(h)), saturation: 0.9, brightness: 1, alpha: 1) }
let heart = [".#.#", "####", "####", ".##."], ab = ["#.##", "####", "#.##", "#.##"]
for r in 0..<4 { for c in 0..<4 {
    let x = 130 + c * 95, y = 720 - r * 95
    let on = Array(heart[r])[c] == "#"
    (on ? hue(Double(r + c) * 0.08) : NSColor(white: 0.16, alpha: 1)).setFill()
    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 78, height: 78)).fill()
} }
for r in 0..<4 { for c in 0..<4 {
    let x = 540 + c * 95, y = 720 - r * 95
    let on = Array(ab[r])[c] == "#"
    (on ? NSColor(calibratedRed: 0.4, green: 0.85, blue: 1, alpha: 1) : NSColor(white: 0.16, alpha: 1)).setFill()
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 80, height: 80), xRadius: 14, yRadius: 14).fill()
} }
let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 118, weight: .heavy), .foregroundColor: NSColor.white]
let t = "LIGHTSHOW" as NSString
let z = t.size(withAttributes: a)
t.draw(at: NSPoint(x: (CGFloat(S) - z.width) / 2, y: 200), withAttributes: a)
let b: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 72, weight: .bold), .foregroundColor: NSColor(calibratedRed: 1, green: 0.55, blue: 0.12, alpha: 1)]
let vs = "v\(v)" as NSString
let vz = vs.size(withAttributes: b)
vs.draw(at: NSPoint(x: (CGFloat(S) - vz.width) / 2, y: 95), withAttributes: b)
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "icon_1024.png"))
