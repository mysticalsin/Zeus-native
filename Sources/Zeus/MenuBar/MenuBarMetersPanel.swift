import SwiftUI
import ZeusCore

/// The panel under the meters item. Shows usage bars, battery time remaining & health,
/// fan speed, live network rate, and independent switches for what appears in the menu bar.
struct MenuBarMetersPanel: View {
    var controller: MenuBarMetersController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Meters")
                .font(Glass.title)
                .foregroundStyle(Theme.cloudPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(MenuBarMeter.allCases) { meter in
                    row(meter)
                }
                extraRow(
                    title: "GPU",
                    value: controller.gpuPercent.map { "\($0)%" } ?? "Unavailable",
                    detail: "",
                    isOn: Binding(get: { controller.showGPU }, set: { controller.setShowGPU($0) }),
                    id: "zeus.meters.toggle.gpu"
                )
                extraRow(
                    title: "Temperature",
                    value: controller.temperatureC.map { "\(Int($0.rounded()))°C" } ?? "Unavailable",
                    detail: "",
                    isOn: Binding(get: { controller.showTemp }, set: { controller.setShowTemp($0) }),
                    id: "zeus.meters.toggle.temp"
                )
                extraRow(
                    title: "Fans",
                    value: controller.fanRPM.map { "\($0) RPM" } ?? "Fanless or idle",
                    detail: "",
                    isOn: Binding(get: { controller.showFans }, set: { controller.setShowFans($0) }),
                    id: "zeus.meters.toggle.fans"
                )
                extraRow(
                    title: "Network",
                    value: "↓ \(SystemTelemetryAlerts.formatRate(controller.networkDownBPS))",
                    detail: "↑ \(SystemTelemetryAlerts.formatRate(controller.networkUpBPS))",
                    isOn: Binding(get: { controller.showNetwork }, set: { controller.setShowNetwork($0) }),
                    id: "zeus.meters.toggle.network"
                )
                extraRow(
                    title: "Usage bar in menu bar",
                    value: controller.showBars ? "Compact bar shown" : "Numbers only",
                    detail: "",
                    isOn: Binding(get: { controller.showBars }, set: { controller.setShowBars($0) }),
                    id: "zeus.meters.toggle.bars"
                )
            }
        }
        .padding(16)
        .frame(width: Theme.panelWidth, alignment: .leading)
        .background(GlassBackdrop().clipShape(RoundedRectangle(cornerRadius: Glass.cardRadius, style: .continuous)))
        .overlay(
            RoundedRectangle(cornerRadius: Glass.cardRadius, style: .continuous)
                .strokeBorder(Glass.hairline)
        )
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("zeus.meters.panel")
        .accessibilityLabel("Zeus meters")
    }

    private func row(_ meter: MenuBarMeter) -> some View {
        let shown = controller.readout.rows.first { $0.meter == meter }
        let value = shown?.value ?? "Unavailable"
        var detail = shown?.detail ?? ""
        if meter == .battery {
            var extras: [String] = detail.isEmpty ? [] : [detail]
            if let time = controller.batteryTimeRemaining { extras.append(time) }
            if let health = controller.batteryHealthPercent { extras.append("Health \(health)%") }
            detail = extras.joined(separator: " · ")
        }
        let barFraction: Double? = switch meter {
        case .cpu: controller.cpuFraction
        case .memory: controller.memoryFraction
        case .battery: controller.batteryFraction
        }
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(meter.name)
                        .font(Glass.bodyStrong)
                        .foregroundStyle(Theme.cloudPrimary)
                    Text(value)
                        .font(Glass.font(12, .semibold).monospacedDigit())
                        .foregroundStyle(Theme.cloudSecondary)
                        .lineLimit(1)
                }
                if let frac = barFraction {
                    usageBar(fraction: frac)
                }
                if !detail.isEmpty {
                    Text(detail)
                        .font(Glass.caption)
                        .foregroundStyle(Theme.cloudQuiet)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(shown?.accessibilityLabel ?? meter.name)
            Spacer(minLength: 8)
            Toggle(meter.name, isOn: binding(meter))
                .toggleStyle(GlassToggleStyle())
                .labelsHidden()
                .accessibilityLabel("Show \(meter.name) in the menu bar")
                .accessibilityIdentifier("zeus.meters.toggle.\(meter.rawValue)")
        }
        .frame(minHeight: 42)
    }

    private func extraRow(title: String, value: String, detail: String, isOn: Binding<Bool>, id: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Glass.bodyStrong)
                    .foregroundStyle(Theme.cloudPrimary)
                Text(detail.isEmpty ? value : "\(value) · \(detail)")
                    .font(Glass.font(11.5, .medium).monospacedDigit())
                    .foregroundStyle(Theme.cloudSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .toggleStyle(GlassToggleStyle())
                .labelsHidden()
                .accessibilityLabel("Show \(title) in the menu bar")
                .accessibilityIdentifier(id)
        }
        .frame(minHeight: 38)
    }

    private func usageBar(fraction: Double) -> some View {
        let clamped = CGFloat(min(1, max(0, fraction)))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(clamped > 0.85 ? Theme.ember : Theme.accent)
                    .frame(width: max(4, geo.size.width * clamped))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private func binding(_ meter: MenuBarMeter) -> Binding<Bool> {
        Binding(
            get: { controller.switches.isOn(meter) },
            set: { controller.set(meter, on: $0) }
        )
    }
}
