import BoseCore
import SwiftUI

struct EqualizerCard: View {
    let eq: EQSettings
    let onChange: @MainActor (EQSettings) -> Void

    private static let presets: [(name: String, eq: EQSettings)] = [
        ("Flat", .flat),
        ("Bass Boost", EQSettings(bass: 5, mid: 0, treble: 1)),
        ("Bass Reducer", EQSettings(bass: -5, mid: 0, treble: 0)),
        ("Treble Boost", EQSettings(bass: 0, mid: 1, treble: 5)),
        ("Vocal", EQSettings(bass: -2, mid: 4, treble: 1)),
    ]

    var body: some View {
        Card(title: "Equalizer") {
            HStack(spacing: 8) {
                Menu("Presets") {
                    ForEach(Self.presets, id: \.name) { preset in
                        Button(preset.name) { onChange(preset.eq) }
                    }
                }
                .menuStyle(.borderlessButton)
                .font(.system(size: 11, weight: .medium))
                .fixedSize()

                if !eq.isFlat {
                    Button("Reset") { onChange(.flat) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
        } content: {
            HStack(alignment: .center, spacing: 6) {
                EQScaleLegend()
                EQBandColumn(label: "Bass", value: eq.bass) {
                    onChange(EQSettings(bass: $0, mid: eq.mid, treble: eq.treble))
                }
                EQBandColumn(label: "Mid", value: eq.mid) {
                    onChange(EQSettings(bass: eq.bass, mid: $0, treble: eq.treble))
                }
                EQBandColumn(label: "Treble", value: eq.treble) {
                    onChange(EQSettings(bass: eq.bass, mid: eq.mid, treble: $0))
                }
            }
        }
    }
}

private struct EQScaleLegend: View {
    var body: some View {
        VStack {
            Text("+10")
            Spacer()
            Text("0")
            Spacer()
            Text("−10")
        }
        .font(.system(size: 9).monospacedDigit())
        .foregroundStyle(.tertiary)
        .frame(width: 24, height: 112, alignment: .trailing)
        .padding(.vertical, 22)
    }
}

private struct EQBandColumn: View {
    let label: String
    let value: Int
    let onChange: @MainActor (Int) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Button {
                if value != 0 { onChange(0) }
            } label: {
                Text(EQSettings.format(value))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(value == 0 ? .secondary : .primary)
                    .frame(minWidth: 28)
            }
            .buttonStyle(.plain)
            .help("Reset \(label) to 0")

            VerticalSlider(
                value: value,
                range: EQSettings.range,
                accessibilityLabel: "\(label) equalizer",
                onChange: onChange
            )
            .frame(width: 26, height: 116)

            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
