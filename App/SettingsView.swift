import AppKit
import SwiftUI

struct SettingsView: View {
    static let windowID = "settings"

    var body: some View {
        TabView {
            ChargingSettings()
                .tabItem { Label("Charging", systemImage: "bolt.batteryblock") }
            ProtectionSettings()
                .tabItem { Label("Protection", systemImage: "shield.lefthalf.filled") }
            ScheduleSettings()
                .tabItem { Label("Schedule", systemImage: "calendar") }
            AppearanceSettings()
                .tabItem { Label("Appearance", systemImage: "paintbrush") }
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 580, height: 620)
    }
}

struct DescribedToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            DescribedLabel(title: title, detail: detail)
        }
    }
}

struct DescribedLabel: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SetupNeededNote: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if !store.isConnected {
            Section {
                Label("Finish the one-time setup in the General tab to change these settings.", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ChargingSettings: View {
    @EnvironmentObject private var store: Store
    @State private var draftLimit: Double?

    var body: some View {
        let s = store.settings
        let status = store.status
        let shownLimit = Int(draftLimit ?? Double(s.limit))
        let canDrain = status?.adapterControlAvailable ?? false
        Form {
            SetupNeededNote()

            Section {
                DescribedToggle(
                    title: "Protect my battery",
                    detail: "Stops charging at the level you choose. Your Mac keeps running from the charger, so nothing changes in how you use it.",
                    isOn: store.binding(\.enabled)
                )
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Stop charging at")
                        Spacer()
                        Text("\(shownLimit)%")
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                    Slider(
                        value: Binding(get: { draftLimit ?? Double(s.limit) }, set: { draftLimit = $0.rounded() }),
                        in: Double(Settings.limitRange.lowerBound)...Double(Settings.limitRange.upperBound)
                    ) {
                        Text("Charge limit")
                    } onEditingChanged: { editing in
                        guard !editing, let value = draftLimit else { return }
                        store.update { $0.limit = Int(value) }
                        draftLimit = nil
                    }
                    .labelsHidden()
                    Text(Advice.limit(shownLimit))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .disabled(!s.enabled)
            } header: {
                Text("Charge limit")
            } footer: {
                Text("Batteries wear fastest when they sit at 100% for hours. Most people keep theirs at 80% and only charge fully before a long day away from power.")
            }

            Section("Let it drift") {
                DescribedToggle(
                    title: "Let the battery drift before charging again",
                    detail: "Once it reaches your limit, the battery may drop a few percent before charging starts again. This avoids lots of tiny top-ups.",
                    isOn: store.binding(\.sailing)
                )
                if s.sailing {
                    Stepper(value: store.binding(\.sailingRange), in: Settings.sailingRangeBounds) {
                        DescribedLabel(title: "Charge again at \(s.limit - s.sailingRange)%", detail: "\(s.sailingRange)% below your limit")
                    }
                }
            }
            .disabled(!s.enabled)

            Section {
                DescribedToggle(
                    title: "Drain to the limit while plugged in",
                    detail: "If the battery is above your limit, for example after a full charge, Even Keel pauses the charger so your Mac runs on battery until it gets down to the limit.",
                    isOn: store.binding(\.autoDischarge)
                )
                DescribedToggle(
                    title: "Keep draining with the lid closed",
                    detail: "Useful with an external display. Otherwise draining waits until you open the lid.",
                    isOn: store.binding(\.dischargeInClamshell)
                )
                .disabled(!s.autoDischarge)
            } header: {
                Text("Drain to limit")
            } footer: {
                if !canDrain && store.isConnected {
                    Text("This Mac can't pause its charger, so draining isn't available.")
                }
            }
            .disabled(!s.enabled || !canDrain)

            Section("Full charge") {
                LabeledContent {
                    Button(status?.state.topUp == true ? "Stop" : "Charge to 100%") {
                        store.setTopUp(status?.state.topUp != true)
                    }
                } label: {
                    DescribedLabel(
                        title: status?.state.topUp == true ? "Charging to 100% now" : "Charge to 100% once",
                        detail: "For a trip or a long day away from power. Your limit comes back after you unplug."
                    )
                }
            }
            .disabled(!s.enabled)

            Section {
                LabeledContent {
                    Button(status?.state.calibration == nil ? "Start" : "Stop") {
                        store.setCalibration(status?.state.calibration == nil)
                    }
                    .disabled(!canDrain)
                } label: {
                    DescribedLabel(
                        title: status?.state.calibration == nil ? "Recalibrate the battery" : (status?.statusText.title ?? "Recalibrating"),
                        detail: status?.state.calibration == nil
                            ? "If the percentage seems wrong, for example it jumps or the Mac shuts down early, this helps macOS measure the battery correctly again."
                            : (status?.statusText.detail ?? "")
                    )
                }
                Stepper(value: store.binding(\.calibrationLow), in: Settings.calibrationLowBounds) {
                    DescribedLabel(title: "First, use the battery down to \(s.calibrationLow)%", detail: "Lower is more thorough but takes longer")
                }
                Stepper(value: store.binding(\.calibrationHoldMinutes), in: Settings.calibrationHoldBounds, step: 15) {
                    DescribedLabel(title: "Then rest at 100% for \(Format.minutes(s.calibrationHoldMinutes))", detail: "Before going back down to your limit")
                }
            } header: {
                Text("Recalibrate")
            } footer: {
                Text("Recalibrating takes several hours. Keep the charger connected the whole time. Once every month or two is plenty.")
            }
            .disabled(!s.enabled)
        }
        .formStyle(.grouped)
        .disabled(!store.isConnected)
    }
}

struct ProtectionSettings: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        let s = store.settings
        Form {
            SetupNeededNote()

            Section {
                DescribedToggle(
                    title: "Pause charging when the battery is hot",
                    detail: "Heat wears batteries faster than anything else. Charging resumes once the battery is \(Int(Engine.heatHysteresis)) °C cooler.",
                    isOn: store.binding(\.heatProtection)
                )
                Stepper(value: store.binding(\.maxTemperature), in: Settings.temperatureBounds, step: 1) {
                    DescribedLabel(
                        title: "Pause above \(Int(s.maxTemperature)) °C",
                        detail: "Right now the battery is \(Format.temperature(store.battery?.temperature ?? 0)) (\(Advice.temperature(store.battery?.temperature ?? 0).lowercased()))."
                    )
                }
                .disabled(!s.heatProtection)
            } header: {
                Text("Heat")
            }

            Section {
                DescribedToggle(
                    title: "Stay awake until the limit is reached",
                    detail: "While your Mac sleeps, Even Keel can't stop charging, so the battery could pass your limit. This keeps the Mac awake only while it charges toward the limit. The screen still turns off.",
                    isOn: store.binding(\.sleepControl)
                )
                DescribedToggle(
                    title: "Don't charge while the Mac sleeps",
                    detail: "Pauses charging whenever the Mac sleeps, so the limit is never passed. The battery won't charge overnight with the lid closed.",
                    isOn: store.binding(\.stopChargingWhenSleeping)
                )
            } header: {
                Text("Sleep")
            }

            Section {
                Picker(selection: store.binding(\.lowPower)) {
                    Text("Leave it to macOS").tag(LowPowerPolicy.system)
                    Text("Turn on while draining").tag(LowPowerPolicy.whileDischarging)
                    Text("Turn on when the battery is low").tag(LowPowerPolicy.onBatteryBelow)
                } label: {
                    DescribedLabel(title: "When to turn it on", detail: "Low Power Mode makes your Mac use less energy so the battery lasts longer.")
                }
                if s.lowPower == .onBatteryBelow {
                    Stepper(value: store.binding(\.lowPowerThreshold), in: Settings.lowPowerThresholdBounds, step: 5) {
                        Text("When on battery below \(s.lowPowerThreshold)%")
                    }
                }
            } header: {
                Text("Low Power Mode")
            }

            Section {
                DescribedToggle(
                    title: "Show status on the MagSafe light",
                    detail: "Green: resting at your limit. Orange: charging. Off: draining. Only visible with a MagSafe cable.",
                    isOn: store.binding(\.controlLED)
                )
            } header: {
                Text("MagSafe light")
            }
        }
        .formStyle(.grouped)
        .disabled(!store.isConnected || !s.enabled)
    }
}

struct ScheduleSettings: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Form {
            SetupNeededNote()
            Section {
                if store.settings.schedule.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nothing scheduled")
                        Text("For example: charge to 100% every Friday at 7:00 before you travel.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(store.settings.schedule) { entry in
                    ScheduleRow(entry: binding(for: entry.id)) {
                        store.update { $0.schedule.removeAll { $0.id == entry.id } }
                    }
                }
                Button {
                    store.update { $0.schedule.append(ScheduleEntry()) }
                } label: {
                    Label("Add a scheduled action", systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
            } header: {
                Text("Do things automatically")
            } footer: {
                Text("If your Mac is asleep at the set time, the action runs when it wakes up, as long as that is within 30 minutes.")
            }
        }
        .formStyle(.grouped)
        .disabled(!store.isConnected || !store.settings.enabled)
    }

    private func binding(for id: UUID) -> Binding<ScheduleEntry> {
        Binding(
            get: { store.settings.schedule.first { $0.id == id } ?? ScheduleEntry(id: id) },
            set: { updated in
                store.update { settings in
                    guard let index = settings.schedule.firstIndex(where: { $0.id == id }) else { return }
                    settings.schedule[index] = updated
                }
            }
        )
    }
}

struct ScheduleRow: View {
    @Binding var entry: ScheduleEntry
    let onDelete: () -> Void

    private var orderedWeekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: entry.hour, minute: entry.minute, second: 0, of: Date()) ?? Date() },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                entry.hour = parts.hour ?? entry.hour
                entry.minute = parts.minute ?? entry.minute
            }
        )
    }

    private var limitChoices: [Int] {
        Array(Set(stride(from: Settings.limitRange.lowerBound, through: Settings.limitRange.upperBound, by: 5)).union([entry.limit])).sorted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Toggle("Active", isOn: $entry.enabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .help(entry.enabled ? "This action is active" : "This action is paused")
                Picker("Action", selection: $entry.action) {
                    Text("Charge to 100%").tag(ScheduleAction.topUp)
                    Text("Recalibrate the battery").tag(ScheduleAction.calibrate)
                    Text("Change the limit").tag(ScheduleAction.setLimit)
                }
                .labelsHidden()
                .fixedSize()
                if entry.action == .setLimit {
                    Picker("New limit", selection: $entry.limit) {
                        ForEach(limitChoices, id: \.self) { Text("to \($0)%").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Spacer(minLength: 0)
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete this action")
            }
            HStack(spacing: 4) {
                ForEach(orderedWeekdays, id: \.self) { day in
                    let selected = entry.weekdays.contains(day)
                    Button {
                        if selected { entry.weekdays.remove(day) } else { entry.weekdays.insert(day) }
                    } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[day - 1])
                            .font(.caption.weight(.medium))
                            .frame(width: 26, height: 22)
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .background(selected ? Color.accentColor : Color.secondary.opacity(0.15), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                    .accessibilityValue(selected ? "On" : "Off")
                }
                Text(Format.weekdays(entry.weekdays))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 6)
                Spacer(minLength: 8)
                Text("at")
                    .foregroundStyle(.secondary)
                DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .fixedSize()
            }
        }
        .padding(.vertical, 4)
        .opacity(entry.enabled ? 1 : 0.55)
    }
}

struct AppearanceSettings: View {
    @AppStorage(PrefKey.menuBarStyle) private var style = MenuBarStyle.iconAndPercent
    @AppStorage(PrefKey.menuBarIcon) private var icon = MenuBarIcon.battery
    @AppStorage(PrefKey.menuBarStateGlyph) private var showGlyph = true
    @AppStorage(PrefKey.popoverHealth) private var showHealth = true
    @AppStorage(PrefKey.popoverTemperature) private var showTemperature = true
    @AppStorage(PrefKey.popoverPower) private var showPower = true
    @AppStorage(PrefKey.popoverPresets) private var showPresets = true
    @AppStorage(PrefKey.popoverActions) private var showActions = true
    @AppStorage(PrefKey.popoverSchedule) private var showSchedule = true

    private static let glyphLegend: [(ChargeMode, String)] = [
        (.holding, "Resting at your limit"),
        (.sailing, "Drifting down before charging again"),
        (.discharging, "Draining to your limit"),
        (.heatPaused, "Paused because the battery is hot"),
        (.topUp, "Charging to 100% once"),
        (.calibrating, "Recalibrating"),
    ]

    var body: some View {
        Form {
            Section("Menu bar") {
                Picker("Show", selection: $style) {
                    ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
                }
                Picker("Icon", selection: $icon) {
                    ForEach(MenuBarIcon.allCases) { option in
                        Label(option.title, systemImage: option.symbol(percent: 75, charging: false)).tag(option)
                    }
                }
                .disabled(!style.showsIcon)
                DescribedToggle(
                    title: "Show a small status symbol",
                    detail: "A tiny symbol next to the icon tells you what Even Keel is doing.",
                    isOn: $showGlyph
                )
                if showGlyph {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Self.glyphLegend, id: \.0) { mode, meaning in
                            Label {
                                Text(meaning).font(.caption)
                            } icon: {
                                Image(systemName: mode.glyph ?? "circle")
                                    .imageScale(.small)
                                    .frame(width: 18, height: 16)
                            }
                        }
                    }
                    .foregroundStyle(.secondary)
                }
            }
            Section {
                DescribedToggle(title: "Limit choices", detail: "Longest life, Everyday and Full buttons under the slider.", isOn: $showPresets)
                DescribedToggle(title: "Quick options", detail: "Charge to 100%, Drain to limit, Let it drift and Pause when hot.", isOn: $showActions)
                DescribedToggle(title: "Battery health and cycles", detail: "How worn the battery is.", isOn: $showHealth)
                DescribedToggle(title: "Temperature", detail: "How warm the battery is right now.", isOn: $showTemperature)
                DescribedToggle(title: "Power", detail: "Charger wattage and how fast the battery is charging or draining.", isOn: $showPower)
                DescribedToggle(title: "Next scheduled action", detail: "A reminder line when something is scheduled.", isOn: $showSchedule)
            } header: {
                Text("Menu bar window")
            } footer: {
                Text("Choose what appears when you click the Even Keel icon.")
            }
        }
        .formStyle(.grouped)
    }
}

struct GeneralSettings: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Form {
            Section {
                DescribedToggle(
                    title: "Open Even Keel when I log in",
                    detail: "The background helper protects your battery either way. This only brings back the menu bar icon.",
                    isOn: Binding(get: { store.launchAtLogin }, set: { store.setLaunchAtLogin($0) })
                )
            }

            Section {
                LabeledContent {
                    Text(helperStatus.text)
                        .foregroundStyle(helperStatus.ok ? Color.green : Color.orange)
                } label: {
                    DescribedLabel(
                        title: "Background helper",
                        detail: "A small program that switches charging on and off. It keeps working when this app is closed."
                    )
                }
                HStack {
                    Button(HelperInstaller.isInstalled ? "Reinstall Helper" : "Set Up Even Keel") { store.installHelper() }
                    if HelperInstaller.isInstalled {
                        Button("Uninstall Helper", role: .destructive) { store.uninstallHelper() }
                    }
                }
            } header: {
                Text("Setup")
            } footer: {
                Text("Uninstalling gives charging back to macOS. macOS asks for your password for both. Version \(HelperInfo.version). Log: \(HelperInfo.logFile)")
            }

            Section {
                LabeledContent {
                    Button("Open Battery Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                } label: {
                    DescribedLabel(
                        title: "Turn off Optimized Battery Charging",
                        detail: "macOS has its own feature that pauses charging. It can get in the way of “Charge to 100% once” and recalibrating, so turn it off in System Settings › Battery › the (i) button next to Battery Health."
                    )
                }
            } header: {
                Text("macOS settings")
            }

            Section("About battery care") {
                Group {
                    Label("Batteries wear fastest when they sit at 100% and when they are hot.", systemImage: "flame")
                    Label("Keeping the charge around 80% while plugged in slows that wear a lot.", systemImage: "leaf")
                    Label("Your Mac still runs at full speed. It simply uses the charger instead of the battery.", systemImage: "powerplug")
                }
                .font(.callout)
            }

            ErrorLine()
        }
        .formStyle(.grouped)
    }

    private var helperStatus: (text: String, ok: Bool) {
        switch store.helperState {
        case .checking: return ("Checking…", true)
        case .notInstalled: return ("Not set up", false)
        case .notResponding: return ("Not responding", false)
        case .outdated: return ("Update ready", false)
        case .running: return ("Running", true)
        }
    }
}
