import Foundation
import ServiceManagement
import SwiftUI

enum HelperState: Equatable {
    case checking
    case notInstalled
    case notResponding
    case outdated
    case running
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var status: DaemonStatus?
    @Published private(set) var localBattery: BatterySnapshot?
    @Published private(set) var helperState: HelperState = .checking
    @Published var errorMessage: String?
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var timer: Timer?
    private var refreshing = false

    init() {
        localBattery = BatteryReader.read()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var battery: BatterySnapshot? { status?.battery ?? localBattery }
    var settings: Settings { status?.settings ?? Settings() }
    var isConnected: Bool { status != nil }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        send(Request(.status), reportErrors: false) { [weak self] in self?.refreshing = false }
    }

    func update(_ change: (inout Settings) -> Void) {
        guard var settings = status?.settings else { return }
        change(&settings)
        status?.settings = settings
        send(Request(.updateSettings, settings: settings))
    }

    func binding<Value>(_ keyPath: WritableKeyPath<Settings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { value in self.update { $0[keyPath: keyPath] = value } }
        )
    }

    func setTopUp(_ on: Bool) { send(Request(on ? .topUp : .stopTopUp)) }
    func setCalibration(_ on: Bool) { send(Request(on ? .startCalibration : .stopCalibration)) }

    func installHelper() {
        runInstaller { try HelperInstaller.install() }
    }

    func uninstallHelper() {
        runInstaller { try HelperInstaller.uninstall() }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            errorMessage = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func runInstaller(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch let error as HelperInstallError where error.cancelled {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        status = nil
        helperState = .checking
        Task {
            try? await Task.sleep(for: .seconds(1))
            refresh()
        }
    }

    private func send(_ request: Request, reportErrors: Bool = true, completion: (() -> Void)? = nil) {
        Task.detached(priority: .userInitiated) {
            let result = Result { try DaemonClient.send(request) }
            await MainActor.run {
                self.receive(result, reportErrors: reportErrors)
                completion?()
            }
        }
    }

    private func receive(_ result: Result<Response, Error>, reportErrors: Bool) {
        switch result {
        case .success(let response):
            if let status = response.status { self.status = status }
            helperState = status?.helperVersion == HelperInfo.version ? .running : .outdated
            if !response.ok && reportErrors { errorMessage = response.error }
        case .failure(let error):
            status = nil
            localBattery = BatteryReader.read()
            helperState = HelperInstaller.isInstalled ? .notResponding : .notInstalled
            if reportErrors { errorMessage = error.localizedDescription }
        }
    }
}
