//
//  UpdateManager.swift
//  Heartbeat
//

import AppKit
import Combine
import Observation
import Sparkle

/// Wraps Sparkle's standard updater controller for SwiftUI views.
@Observable
@MainActor
final class UpdateManager {
    private let controller: SPUStandardUpdaterController?
    private var cancellable: AnyCancellable?

    private(set) var canCheckForUpdates = false

    init(preview: Bool = false) {
        guard !preview else {
            self.controller = nil
            self.canCheckForUpdates = true
            return
        }

        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        self.canCheckForUpdates = controller.updater.canCheckForUpdates

        cancellable = controller.updater
            .publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] canCheck in
                self?.canCheckForUpdates = canCheck
            }
    }

    func checkForUpdates() {
        NSApplication.shared.activate()
        controller?.checkForUpdates(nil)
    }
}
