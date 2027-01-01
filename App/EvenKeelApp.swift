import AppKit
import SwiftUI

@main
struct EvenKeelApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environmentObject(store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)

        Window("Even Keel Settings", id: SettingsView.windowID) {
            SettingsView()
                .environmentObject(store)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var store: Store
    @AppStorage(PrefKey.menuBarStyle) private var style = MenuBarStyle.iconAndPercent
    @AppStorage(PrefKey.menuBarIcon) private var icon = MenuBarIcon.battery
    @AppStorage(PrefKey.menuBarStateGlyph) private var showGlyph = true

    var body: some View {
        Image(nsImage: rendered)
    }

    // A status item only shows one image or one text, so the whole label is drawn into a template image.
    private var rendered: NSImage {
        let renderer = ImageRenderer(content: content.foregroundStyle(.black))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = true
        return image
    }

    private var content: some View {
        let percent = store.battery?.percent
        let charging = store.battery?.isCharging ?? false
        return HStack(spacing: 3) {
            if style.showsIcon {
                Image(systemName: icon.symbol(percent: percent ?? 0, charging: charging))
            }
            if showGlyph, let glyph = store.status?.decision.mode.glyph {
                Image(systemName: glyph)
                    .font(.system(size: 10, weight: .bold))
            }
            if style.showsPercent {
                Text(percent.map { "\($0)%" } ?? "—")
                    .monospacedDigit()
            }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.vertical, 1)
    }
}
