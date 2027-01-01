import AppKit
import SwiftUI

struct PopoverView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.openWindow) private var openWindow

    @AppStorage(PrefKey.popoverHealth) private var showHealth = true
    @AppStorage(PrefKey.popoverTemperature) private var showTemperature = true
    @AppStorage(PrefKey.popoverPower) private var showPower = true
    @AppStorage(PrefKey.popoverPresets) private var showPresets = true
    @AppStorage(PrefKey.popoverActions) private var showActions = true
    @AppStorage(PrefKey.popoverSchedule) private var showSchedule = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusHeader()
            SetupBanner()
            if store.isConnected {
                LimitCard(showChoices: showPresets)
                if showActions { QuickOptions() }
            }
            if showHealth || showTemperature || showPower {
                BatteryFacts(showHealth: showHealth, showTemperature: showTemperature, showPower: showPower)
            }
            if store.isConnected, showSchedule, let next = NextScheduledAction(store.settings.schedule) {
                Label(next.text, systemImage: "calendar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ErrorLine()
            Divider()
            HStack {
                Button("Settings…") {
                    openWindow(id: SettingsView.windowID)
                    NSApp.activate()
                }
                Spacer()
                Button("Quit Even Keel") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(16)
        .frame(width: 360)
    }
}

private struct StatusHeader: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        let battery = store.battery
        let text = statusText
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Text(battery.map { "\($0.percent)%" } ?? "—")
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                VStack(alignment: .leading, spacing: 3) {
                    Text(text.title)
                        .font(.headline)
                        .foregroundStyle(text.tint == .secondary ? Color.primary : text.tint)
                    Text(text.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if store.isConnected {
                    Toggle("Protect battery", isOn: store.binding(\.enabled))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .help(store.settings.enabled ? "Battery protection is on. Turn off to charge to 100% like normal." : "Turn on to stop charging at your limit.")
                }
            }
            if let battery {
                BatteryGauge(
                    percent: battery.percent,
                    limit: store.isConnected && store.settings.enabled ? store.status?.decision.target : nil,
                    resumeAt: sailingResume,
                    tint: store.status?.decision.mode.tint ?? .secondary
                )
            }
        }
    }

    private var sailingResume: Int? {
        guard let status = store.status, status.settings.enabled, status.settings.sailing, !status.state.topUp else { return nil }
        return status.settings.limit - status.settings.sailingRange
    }

    private var statusText: StatusText {
        if let status = store.status { return status.statusText }
        guard let battery = store.battery else {
            return StatusText(title: "No battery found", detail: "Even Keel works on MacBooks.", tint: .secondary)
        }
        return StatusText(
            title: battery.pluggedIn ? "Plugged in" : "Running on battery",
            detail: "Finish the one-time setup below and Even Keel will start protecting your battery.",
            tint: .secondary
        )
    }
}

struct BatteryGauge: View {
    let percent: Int
    let limit: Int?
    let resumeAt: Int?
    let tint: Color

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    if let limit, let resumeAt, resumeAt < limit {
                        Rectangle()
                            .fill(Color.blue.opacity(0.18))
                            .frame(width: width * CGFloat(limit - resumeAt) / 100)
                            .offset(x: width * CGFloat(resumeAt) / 100)
                    }
                    Capsule()
                        .fill((tint == .secondary ? Color.primary.opacity(0.55) : tint).gradient)
                        .frame(width: max(10, width * CGFloat(percent) / 100))
                    if let limit {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.primary)
                            .frame(width: 3, height: 18)
                            .offset(x: min(width - 3, max(0, width * CGFloat(limit) / 100 - 1.5)))
                    }
                }
                .clipShape(Capsule().inset(by: -4))
            }
            .frame(height: 12)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    if let limit {
                        Text("Stops at \(limit)%")
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                            .fixedSize()
                            .position(x: min(geo.size.width - 38, max(38, geo.size.width * CGFloat(limit) / 100)), y: geo.size.height / 2)
                    }
                }
            }
            .frame(height: 14)
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(limit.map { "Battery \(percent) percent. Charging stops at \($0) percent." } ?? "Battery \(percent) percent.")
    }
}

private struct LimitCard: View {
    @EnvironmentObject private var store: Store
    let showChoices: Bool
    @State private var draft: Double?

    private struct Choice: Identifiable {
        let value: Int
        let name: String
        var id: Int { value }
    }

    private static let choices = [
        Choice(value: 60, name: "Longest life"),
        Choice(value: 80, name: "Everyday"),
        Choice(value: 100, name: "Full"),
    ]

    var body: some View {
        let limit = store.settings.limit
        let shown = Int(draft ?? Double(limit))
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Stop charging at")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(shown)%")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                }
                Slider(
                    value: Binding(get: { draft ?? Double(limit) }, set: { draft = $0.rounded() }),
                    in: Double(Settings.limitRange.lowerBound)...Double(Settings.limitRange.upperBound)
                ) { editing in
                    guard !editing, let value = draft else { return }
                    store.update { $0.limit = Int(value) }
                    draft = nil
                }
                .accessibilityLabel("Charge limit")
                if showChoices {
                    HStack(spacing: 6) {
                        ForEach(Self.choices) { choice in
                            ChoiceChip(title: choice.name, value: "\(choice.value)%", selected: choice.value == shown) {
                                store.update { $0.limit = choice.value }
                            }
                        }
                    }
                }
                Text(Advice.limit(shown))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabled(!store.settings.enabled)
        .opacity(store.settings.enabled ? 1 : 0.5)
    }
}

private struct ChoiceChip: View {
    let title: String
    let value: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(title).font(.caption.weight(.medium))
                Text(value).font(.caption2).monospacedDigit().opacity(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Color.accentColor : Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(value)")
    }
}

private struct QuickOptions: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        let s = store.settings
        let state = store.status?.state
        let canDrain = store.status?.adapterControlAvailable ?? false
        Card(padding: 4) {
            VStack(spacing: 0) {
                OptionRow(
                    symbol: "arrow.up.to.line",
                    title: "Charge to 100% once",
                    detail: "For a day away from a charger. Your limit comes back after you unplug.",
                    isOn: Binding(get: { state?.topUp ?? false }, set: { store.setTopUp($0) })
                )
                Divider().padding(.leading, 40)
                OptionRow(
                    symbol: "arrow.down.to.line",
                    title: "Drain to limit",
                    detail: "If the battery is above \(s.limit)%, use it instead of the charger until it gets there.",
                    isOn: store.binding(\.autoDischarge)
                )
                .disabled(!canDrain)
                Divider().padding(.leading, 40)
                OptionRow(
                    symbol: "sailboat",
                    title: "Let it drift",
                    detail: "Wait until \(s.limit - s.sailingRange)% before charging again, instead of topping up every 1%.",
                    isOn: store.binding(\.sailing)
                )
                Divider().padding(.leading, 40)
                OptionRow(
                    symbol: "thermometer.medium",
                    title: "Pause when hot",
                    detail: "Stop charging while the battery is above \(Int(s.maxTemperature)) °C.",
                    isOn: store.binding(\.heatProtection)
                )
            }
        }
        .disabled(!s.enabled)
        .opacity(s.enabled ? 1 : 0.5)
    }
}

struct OptionRow: View {
    let symbol: String
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .help(detail)
    }
}

private struct BatteryFacts: View {
    @EnvironmentObject private var store: Store
    let showHealth: Bool
    let showTemperature: Bool
    let showPower: Bool

    var body: some View {
        let battery = store.battery ?? BatterySnapshot()
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    if showHealth {
                        Fact(
                            label: "Health",
                            value: battery.healthPercent.map { String(format: "%.0f%%", min($0, 100)) } ?? "—",
                            note: Advice.health(battery.healthPercent),
                            help: "How much charge the battery can hold compared with when it was new."
                        )
                        Fact(
                            label: "Charge cycles",
                            value: "\(battery.cycleCount)",
                            note: "of about 1,000",
                            help: "One cycle is using 100% of the battery's charge, in one go or spread over several days. MacBook batteries are designed for about 1,000."
                        )
                    }
                    if showTemperature {
                        Fact(
                            label: "Temperature",
                            value: Format.temperature(battery.temperature),
                            note: Advice.temperature(battery.temperature),
                            help: "Batteries wear faster when they are hot, especially while charging."
                        )
                    }
                }
                if showPower, battery.pluggedIn || battery.adapterWatts != nil {
                    HStack(spacing: 6) {
                        Image(systemName: "powerplug")
                            .foregroundStyle(.secondary)
                        Text(powerLine(battery))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func powerLine(_ battery: BatterySnapshot) -> String {
        let charger = battery.adapterWatts.map { "\($0) W charger" } ?? "Charger"
        return "\(charger) · Battery: \(Format.batteryPower(battery))"
    }
}

private struct Fact: View {
    let label: String
    let value: String
    let note: String
    let help: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(note)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(help)
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct SetupBanner: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if let content {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Label(content.title, systemImage: content.symbol)
                        .font(.callout.weight(.semibold))
                    Text(content.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let button = content.button {
                        Button(button) { store.installHelper() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .padding(.top, 2)
                    }
                }
            }
        }
    }

    private var content: (symbol: String, title: String, detail: String, button: String?)? {
        switch store.helperState {
        case .checking, .running:
            guard let status = store.status else { return nil }
            if !status.controlsAvailable {
                return ("exclamationmark.triangle", "This Mac can't be controlled",
                        "Even Keel couldn't find the charging controls on this Mac, so it can only show battery details.", nil)
            }
            if let error = status.lastError {
                return ("exclamationmark.triangle", "Something went wrong", error, nil)
            }
            return nil
        case .notInstalled:
            return ("lock.shield", "One-time setup",
                    "To control charging, Even Keel installs a small helper that runs in the background, even when this window is closed. macOS will ask for your password once.",
                    "Set Up Even Keel")
        case .notResponding:
            return ("exclamationmark.triangle", "The background helper isn't responding",
                    "Reinstalling it usually fixes this. macOS will ask for your password.", "Reinstall Helper")
        case .outdated:
            return ("arrow.down.circle", "Finish updating",
                    "This version of Even Keel comes with a newer background helper. Install it to finish the update.", "Install Update")
        }
    }
}

struct ErrorLine: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if let message = store.errorMessage {
            HStack(alignment: .top) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button {
                    store.errorMessage = nil
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Dismiss")
            }
        }
    }
}

struct NextScheduledAction {
    let text: String

    init?(_ entries: [ScheduleEntry], now: Date = Date(), calendar: Calendar = .current) {
        let upcoming = entries.filter(\.enabled).compactMap { entry -> (ScheduleEntry, Date)? in
            let dates = entry.weekdays.compactMap { weekday -> Date? in
                var components = DateComponents()
                components.weekday = weekday
                components.hour = entry.hour
                components.minute = entry.minute
                return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
            }
            return dates.min().map { (entry, $0) }
        }
        guard let (entry, date) = upcoming.min(by: { $0.1 < $1.1 }) else { return nil }
        let when = date.formatted(.relative(presentation: .named))
        switch entry.action {
        case .topUp: text = "Next: charge to 100% \(when)"
        case .calibrate: text = "Next: recalibrate the battery \(when)"
        case .setLimit: text = "Next: change the limit to \(entry.limit)% \(when)"
        }
    }
}
