//
//  MenuBarPreferences.swift
//  Heartbeat
//

import Foundation
import Observation

/// Metrics that can be displayed next to the menu bar icon.
nonisolated enum MenuBarMetric: String, CaseIterable, Identifiable, Sendable {
    case cpu
    case memory
    case temperature
    case network
    case disk

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Mem"
        case .temperature: "Temp"
        case .network: "Net"
        case .disk: "Disk"
        }
    }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .temperature: "Temperature"
        case .network: "Network I/O"
        case .disk: "Disk I/O"
        }
    }
}

/// Persisted selection of which metrics appear in the menu bar status item.
@Observable
@MainActor
final class MenuBarPreferences {
    private static let storageKey = "menuBarMetrics"
    private let defaults: UserDefaults?

    var selectedMetrics: Set<MenuBarMetric> {
        didSet { save() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let stored = defaults.stringArray(forKey: Self.storageKey) {
            self.selectedMetrics = Set(stored.compactMap(MenuBarMetric.init(rawValue:)))
        } else {
            self.selectedMetrics = [.cpu, .temperature]
        }
    }

#if DEBUG
    init(preview metrics: Set<MenuBarMetric>) {
        self.defaults = nil
        self.selectedMetrics = metrics
    }
#endif

    /// Selected metrics in canonical display order.
    var orderedSelection: [MenuBarMetric] {
        MenuBarMetric.allCases.filter { selectedMetrics.contains($0) }
    }

    func isSelected(_ metric: MenuBarMetric) -> Bool {
        selectedMetrics.contains(metric)
    }

    func toggle(_ metric: MenuBarMetric) {
        if selectedMetrics.contains(metric) {
            selectedMetrics.remove(metric)
        } else {
            selectedMetrics.insert(metric)
        }
    }

    private func save() {
        defaults?.set(orderedSelection.map(\.rawValue), forKey: Self.storageKey)
    }
}
