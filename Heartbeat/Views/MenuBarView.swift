//
//  MenuBarView.swift
//  Heartbeat
//

import SwiftUI
import AppKit

/// Status item content: icon plus whichever vitals the user enabled.
struct MenuBarLabel: View {
    let monitor: SystemMonitor
    let preferences: MenuBarPreferences

    var body: some View {
        if let text {
            Label {
                Text(text)
                    .monospacedDigit()
            } icon: {
                Image(systemName: "waveform.path.ecg")
            }
        } else {
            Image(systemName: "waveform.path.ecg")
        }
    }

    private var text: String? {
        let metrics = preferences.orderedSelection
        guard !metrics.isEmpty else { return nil }
        guard let snapshot = monitor.snapshot else { return "—" }

        let showCPULabel = preferences.isSelected(.memory)
        var parts: [String] = []
        for metric in metrics {
            switch metric {
            case .cpu:
                let pct = Formatters.percent(snapshot.cpu.busy)
                parts.append(showCPULabel ? "CPU \(pct)" : pct)
            case .memory:
                parts.append("MEM \(Formatters.percent(snapshot.memory.usedFraction))")
            case .temperature:
                if let temperature = snapshot.temperatures.cpuAverage ?? snapshot.temperatures.dieAverage {
                    parts.append(Formatters.temperatureCompact(temperature))
                }
            case .network:
                let down = Formatters.rateCompact(snapshot.network.downloadBytesPerSecond)
                let up = Formatters.rateCompact(snapshot.network.uploadBytesPerSecond)
                parts.append("↓\(down) ↑\(up)")
            case .disk:
                let read = Formatters.rateCompact(snapshot.disk.readBytesPerSecond)
                let write = Formatters.rateCompact(snapshot.disk.writeBytesPerSecond)
                parts.append("R \(read) W \(write)")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Compact popover shown when the status item is clicked.
struct MenuBarView: View {
    @Environment(SystemMonitor.self) private var monitor
    @Environment(LoginItemManager.self) private var loginItem
    @Environment(UpdateManager.self) private var updater
    @Environment(MenuBarPreferences.self) private var menuBarPreferences
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let snapshot = monitor.snapshot {
                HStack {
                    Text(monitor.systemInfo.chipName)
                        .font(.headline)
                    Spacer()
                    StatusBadge(text: snapshot.thermalState.label, systemImage: "flame",
                                color: snapshot.thermalState.color)
                }

                MeterRow(title: "CPU",
                         value: Formatters.percent(snapshot.cpu.busy),
                         fraction: snapshot.cpu.busy,
                         color: SeriesColor.primary)

                MeterRow(title: "Memory",
                         value: "\(Formatters.bytes(snapshot.memory.used)) of \(Formatters.bytes(snapshot.memory.total))",
                         fraction: snapshot.memory.usedFraction,
                         color: SeriesColor.primary)

                if let temperature = snapshot.temperatures.cpuAverage ?? snapshot.temperatures.dieAverage {
                    let level = TemperatureLevel(celsius: temperature)
                    MeterRow(title: snapshot.temperatures.cpuAverage == nil ? "SoC die" : "CPU temperature",
                             value: "\(Formatters.temperature(temperature)) · \(level.label)",
                             fraction: min(temperature / 110, 1),
                             color: level.color)
                }

                Divider()

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Label("Network", systemImage: "network")
                            .foregroundStyle(.secondary)
                        rate("arrow.down", snapshot.network.downloadBytesPerSecond)
                        rate("arrow.up", snapshot.network.uploadBytesPerSecond)
                    }
                    GridRow {
                        Label("Disk", systemImage: "internaldrive")
                            .foregroundStyle(.secondary)
                        rate("arrow.down", snapshot.disk.readBytesPerSecond)
                        rate("arrow.up", snapshot.disk.writeBytesPerSecond)
                    }
                }
                .font(.callout)
            } else {
                ProgressView("Reading vitals…")
                    .frame(maxWidth: .infinity)
            }

            Divider()

            menuBarRow

            Divider()

            loginItemRow

            HStack {
                Button("Open Dashboard") {
                    openWindow(id: DashboardWindow.id)
                    NSApplication.shared.activate()
                }
                .keyboardShortcut(.defaultAction)
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear { loginItem.refresh() }
    }

    private var menuBarRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Menu Bar")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(MenuBarMetric.allCases) { metric in
                    let active = menuBarPreferences.isSelected(metric)
                    Button {
                        menuBarPreferences.toggle(metric)
                    } label: {
                        Text(metric.shortLabel)
                            .font(.caption)
                            .fontWeight(active ? .medium : .regular)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(active ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(active ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 1)
                            )
                            .foregroundStyle(active ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Show \(metric.title) in the menu bar")
                }
            }
        }
    }

    private var loginItemRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Launch at Login", isOn: Binding(
                    get: { loginItem.isEnabled || loginItem.needsApproval },
                    set: { loginItem.setEnabled($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.callout)
                Spacer()
                Button("Check for Updates…") {
                    updater.checkForUpdates()
                }
                .buttonStyle(.link)
                .font(.callout)
                .disabled(!updater.canCheckForUpdates)
            }

            if loginItem.needsApproval {
                HStack(spacing: 4) {
                    Text("Needs approval in System Settings.")
                    Button("Open") { loginItem.openSystemSettings() }
                        .buttonStyle(.link)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if let error = loginItem.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func rate(_ symbol: String, _ bytesPerSecond: Double) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(Formatters.rate(bytesPerSecond))
                .monospacedDigit()
        }
        .frame(minWidth: 80, alignment: .leading)
    }
}

/// Title and value over a thin tinted bar.
struct MeterRow: View {
    let title: String
    let value: String
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .font(.callout)
            ProgressView(value: min(max(fraction, 0), 1))
                .tint(color)
        }
    }
}

#if DEBUG
#Preview("Menu bar popover") {
    MenuBarView()
        .environment(SystemMonitor(previewSnapshot: PreviewData.snapshot, info: PreviewData.info))
        .environment(LoginItemManager())
        .environment(UpdateManager(preview: true))
        .environment(MenuBarPreferences(preview: [.cpu, .temperature]))
}
#endif

