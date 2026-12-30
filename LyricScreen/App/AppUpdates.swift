// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import AppKit
import Combine
import Sparkle

@MainActor
final class AppUpdates: NSObject, NSApplicationDelegate, SPUUpdaterDelegate, ObservableObject {
    @Published private(set) var canCheck = false
    @Published private(set) var automaticallyChecks = false
    @Published private(set) var automaticallyInstalls = false
    @Published private(set) var checkingInSettings = false
    @Published private(set) var startupError: String?
    @Published private(set) var requestedSettingsCheck = false
    @Published private(set) var availableVersionAfterInstallation: String?

    private static let pendingBuildKey = "SparklePendingInstalledBuild"
    let installedVersion: String?
    private var verifyingInstallation = false
    private var settingsAreOpen = false
    private var installationCheckResult: (any Error)?
    private var foundInstallationUpdateVersion: String?
    private var cancelCheck: (() -> Void)?

    private lazy var userDriver: SettingsUpdateDriver = {
        let driver = SettingsUpdateDriver(hostBundle: .main, delegate: nil)
        driver.didStartChecking = { [weak self] cancel in
            self?.cancelCheck = cancel
            self?.checkingInSettings = true
        }
        driver.didEndChecking = { [weak self] in self?.finishChecking() }
        return driver
    }()
    private lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: userDriver, delegate: self)

    override init() {
        let defaults = UserDefaults.standard
        let expected = defaults.string(forKey: Self.pendingBuildKey)
        defaults.removeObject(forKey: Self.pendingBuildKey)
        let bundle = Bundle.main
        if let expected, expected == bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
            installedVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        } else {
            installedVersion = nil
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .assign(to: &$automaticallyChecks)
        updater.publisher(for: \.automaticallyDownloadsUpdates)
            .assign(to: &$automaticallyInstalls)
        do {
            try updater.start()
        } catch {
            canCheck = false
            startupError = error.localizedDescription
            return
        }

        if installedVersion != nil {
            verifyingInstallation = true
            updater.checkForUpdateInformation()
        }
    }

    func requestSettingsCheck() {
        requestedSettingsCheck = true
    }

    func checkForUpdates() {
        requestedSettingsCheck = false
        guard updater.canCheckForUpdates, !checkingInSettings else { return }
        availableVersionAfterInstallation = nil
        updater.checkForUpdates()
    }

    func cancelUpdateCheck() {
        let cancel = cancelCheck
        finishChecking()
        cancel?()
    }

    private func finishChecking() {
        cancelCheck = nil
        checkingInSettings = false
    }

    func settingsDidOpen() {
        settingsAreOpen = true
        showInstallationCheckResultIfReady()
    }

    func settingsDidClose() {
        settingsAreOpen = false
    }

    private func showInstallationCheckResultIfReady() {
        guard settingsAreOpen, let result = installationCheckResult else { return }
        installationCheckResult = nil
        let error = result as NSError
        if error.domain == SUSparkleErrorDomain && error.code == Int(SUError.noUpdateError.rawValue) {
            userDriver.showUpdateNotFoundWithError(result, acknowledgement: {})
        } else {
            userDriver.showUpdaterError(result, acknowledgement: {})
        }
    }

    func setAutomaticallyChecks(_ enabled: Bool) {
        updater.automaticallyChecksForUpdates = enabled
    }

    func setAutomaticallyInstalls(_ enabled: Bool) {
        updater.automaticallyDownloadsUpdates = enabled
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        UserDefaults.standard.set(item.versionString, forKey: Self.pendingBuildKey)
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        if verifyingInstallation {
            foundInstallationUpdateVersion = item.displayVersionString
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if verifyingInstallation, updateCheck == .updateInformation {
            verifyingInstallation = false
            // A probing check finding a valid update completes without an error.
            // Keep that result separately so Settings can show the next version.
            availableVersionAfterInstallation = error == nil ? foundInstallationUpdateVersion : nil
            foundInstallationUpdateVersion = nil
            installationCheckResult = error
            showInstallationCheckResultIfReady()
        }
        finishChecking()
    }
}
