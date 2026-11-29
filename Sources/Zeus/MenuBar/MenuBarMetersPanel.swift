import SwiftUI
import ZeusCore

/// The panel under the meters item. Each switch hides that reading in the menu bar.
struct MenuBarMetersPanel: View {
    var controller: MenuBarMetersController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Meters")
                .font(Glass.title)
                .foregroundStyle(Theme.cloudPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("CPU, memory and battery, in the menu bar.")
                .font(Glass.caption)
                .foregroundStyle(Theme.cloudSecondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(MenuBarMeter.allCases) { meter in
                    row(meter)
                }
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
        let detail = shown?.detail ?? ""
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(meter.name)
                    .font(Glass.bodyStrong)
                    .foregroundStyle(Theme.cloudPrimary)
                Text(value)
                    .font(Glass.font(12, .semibold).monospacedDigit())
                    .foregroundStyle(Theme.cloudSecondary)
                    .lineLimit(1)
                Text(detail.isEmpty ? " " : detail)
                    .font(Glass.caption)
                    .foregroundStyle(Theme.cloudQuiet)
                    .lineLimit(1)
                    .accessibilityHidden(detail.isEmpty)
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
        .frame(minHeight: 44)
    }

    private func binding(_ meter: MenuBarMeter) -> Binding<Bool> {
        Binding(
            get: { controller.switches.isOn(meter) },
            set: { controller.set(meter, on: $0) }
        )
    }
}
