import SwiftUI
import AriaCore

@main
struct AriaControl: App {
    init() {
        if CommandLine.arguments.contains("--status") {
            do {
                let s = try Mouse.read()
                print("Profile \(s.profile + 1), stage \(s.settings.activeStage + 1), \(s.settings.dpi[s.settings.activeStage]) DPI, \(s.settings.pollingRate) Hz")
                exit(0)
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
        }
    }
    var body: some Scene {
        Window("Aria Control", id: "settings") { ControlPanel() }
            .defaultSize(width: 500, height: 700)
            .windowResizability(.contentMinSize)
    }
}
