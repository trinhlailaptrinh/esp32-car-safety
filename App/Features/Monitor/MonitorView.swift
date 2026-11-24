import SwiftUI

struct MonitorView: View {
    @Environment(VehicleMonitor.self) private var monitor
    @Environment(\.dynamicTypeSize) private var typeSize

    private var summary: MonitorSummary {
        MonitorSummary(status: monitor.status, connection: monitor.connection, isSimulated: monitor.isSimulated,
                       lastUpdate: monitor.lastUpdate)
    }

    var body: some View {
        let summary = summary
        ScrollView {
            VStack(spacing: Theme.spacing) {
                if summary.showsSimulationLabel { SimulationBadge() }
                GaugeDial(summary: summary)
                VStack(spacing: Theme.spacing / 3) {
                    Text(summary.headline).font(Theme.title(.title2))
                    if !summary.detail.isEmpty { Text(summary.detail).font(Theme.body()) }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Theme.Palette.text)
                if let notice = summary.sensorOffNotice {
                    Label(notice, systemImage: "exclamationmark.triangle")
                        .symbolVariant(Theme.symbolVariant)
                        .font(Theme.body())
                        .foregroundStyle(Theme.Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .themeCard()
                        .accessibilityIdentifier("sensor-off-notice")
                }
                readings(summary.reading)
                lamps(summary.lamps)
            }
            .padding(Theme.spacing)
        }
        .background(Theme.Palette.background)
        .safeAreaInset(edge: .bottom) { actions(summary).background(Theme.Palette.background) }
        .sensoryFeedback(.warning, trigger: summary.tone) { _, tone in tone == .warning || tone == .danger }
    }

    private func readings(_ current: MonitorReading) -> some View {
        let values: (String, String, String) = switch current {
        case .live(let co, let gas): ("\(co)", "\(gas)", "ppm ước lượng")
        case .stale(let co, let gas, let note): ("\(co)", "\(gas)", "ppm ước lượng · \(note)")
        case .unavailable(let text): (text, text, "ppm ước lượng")
        }
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.spacing))
            : AnyLayout(HStackLayout(spacing: Theme.spacing))
        return layout {
            reading("CO", values.0, values.2, limit: "Ngưỡng 50 / 200")
            reading("Khí cháy", values.1, values.2, limit: "Ngưỡng 1000 / 5000")
        }
    }

    private func reading(_ title: String, _ value: String, _ unit: String, limit: String) -> some View {
        VStack(spacing: 2) {
            Text(title).themeSectionHeader()
            Text(value).font(Theme.numeric(.largeTitle)).contentTransition(.numericText())
            Text(unit).font(Theme.body(.caption))
            Text(limit).font(Theme.body(.caption)).foregroundStyle(Theme.Palette.secondaryText)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .themeCard()
        .accessibilityElement(children: .combine)
    }

    private func lamps(_ lamps: [MonitorLamp]) -> some View {
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())]
                    : [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.spacing) {
            ForEach(lamps, id: \.title) { lamp in
                HStack(spacing: Theme.spacing / 2) {
                    Image(systemName: lamp.symbol).symbolVariant(lamp.isLit ? .fill : .none)
                        .foregroundStyle(lamp.isLit ? Theme.Palette.accent : Theme.Palette.secondaryText)
                    VStack(alignment: .leading) {
                        Text(lamp.title).font(Theme.body(.caption)).foregroundStyle(Theme.Palette.secondaryText)
                        Text(lamp.value).font(Theme.body())
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func actions(_ summary: MonitorSummary) -> some View {
        VStack(spacing: Theme.spacing / 2) {
            if summary.needsAcknowledge, let book = monitor.status?.playbook {
                Button(book.acknowledgeTitle) { monitor.acknowledge() }.buttonStyle(PrimaryButtonStyle())
            }
            switch summary.action {
            case .none: EmptyView()
            case .parkSwitch(let isOn):
                Toggle("Đỗ xe", isOn: Binding(get: { isOn }, set: { monitor.send(.setParked($0)) }))
                    .font(Theme.body()).frame(minHeight: Theme.minTapSize).disabled(monitor.busy)
                    .accessibilityIdentifier("park-switch")
            case .retry:
                Button("Thử lại") { monitor.reconnect() }.buttonStyle(PrimaryButtonStyle())
                simulationButton
            case .connectDevice:
                Button("Nối thiết bị") { monitor.reconnect() }.buttonStyle(PrimaryButtonStyle())
                simulationButton
            }
        }
        .padding(.horizontal, Theme.spacing)
        .sensoryFeedback(.impact, trigger: monitor.status?.parked)
    }

    @ViewBuilder private var simulationButton: some View {
        if !monitor.isSimulated {
            Button("Chuyển sang mô phỏng") { monitor.useSimulation() }
                .font(Theme.body()).frame(minHeight: Theme.minTapSize)
        }
    }
}
