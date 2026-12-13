// LightShow Light Playground (Mantra). Marko, 13.12.2026: "create something called LightShow. Inside put E16 and Hercules
// inside this app ... make me LightShow app ... with all the presets and it's like a playlist I can do check marks and then
// I play all different figures and now build one figure called a scrolling text and make all alphabet scroll through the
// devices." Then: "Let's call this application LightShow Light Playground."
// The playlist and devices: Show.swift; the figures: Figures.swift, Canvas.swift; the API: Api.swift (127.0.0.1:8976).
import SwiftUI
import AppKit

let VERSION = 4
let APP_NAME = "LightShow Light Playground (Mantra)"

@main
struct LightShowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup("LightShow Light Playground · v\(VERSION)") {
            MainView().environmentObject(Show.shared).frame(minWidth: 1060, minHeight: 700)
        }
        .defaultSize(width: 1320, height: 860)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        let show = Show.shared
        Api.shared.start()
        // the lights keep going: a show that was playing when the app quit plays again at start (or with --play)
        if CommandLine.arguments.contains("--play") || UserDefaults.standard.bool(forKey: "wasPlaying") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if !show.playing { show.play() } }
        }
        Updater.checkAtStart()
    }
    /// The window can close; the show goes on (the Dock icon brings the window back).
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ n: Notification) {
        let s = Show.shared
        if s.playing {
            let was = UserDefaults.standard.bool(forKey: "wasPlaying")
            s.stop()
            UserDefaults.standard.set(was, forKey: "wasPlaying")      // quitting is not STOP: it plays again next time
            Thread.sleep(forTimeInterval: 1.0)                          // the devices are given back first
        }
    }
}

struct K {
    static let bg = Color(red: 0.085, green: 0.09, blue: 0.10)
    static let panel = Color(red: 0.125, green: 0.13, blue: 0.145)
    static let well = Color(red: 0.05, green: 0.052, blue: 0.06)
    static let line = Color.white.opacity(0.08)
    static let dim = Color.white.opacity(0.55)
    static let accent = Color(red: 1, green: 0.55, blue: 0.12)
    static let go = Color(red: 0.2, green: 0.78, blue: 0.4)
}

func fmt(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }
