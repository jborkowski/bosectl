import BoseCore
import SwiftUI

struct NoiseControlCard: View {
    let settings: AudioSettingsState
    let onChange: @MainActor (AudioSettingsState) -> Void

    var body: some View {
        Card(title: "Noise Control") {
            Toggle("Noise Cancellation", isOn: binding(\.ancEnabled))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        } content: {
            VStack(spacing: 2) {
                Slider(value: levelBinding, in: 0...10, step: 1)
                    .disabled(!settings.ancEnabled)
                HStack {
                    Text("Aware")
                    Spacer()
                    Text("\(settings.quietLevel)/10")
                        .monospacedDigit()
                    Spacer()
                    Text("Quiet")
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Picker("Spatial", selection: binding(\.spatial)) {
                    ForEach(SpatialMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Toggle("Wind", systemImage: "wind", isOn: binding(\.windBlock))
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help("Wind Block")
            }
            .controlSize(.small)
        }
    }

    private var levelBinding: Binding<Double> {
        Binding(
            get: { Double(settings.quietLevel) },
            set: { newValue in
                var updated = settings
                updated.quietLevel = Int(newValue.rounded())
                onChange(updated)
            }
        )
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AudioSettingsState, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { newValue in
                var updated = settings
                updated[keyPath: keyPath] = newValue
                onChange(updated)
            }
        )
    }
}

struct QC35NoiseCard: View {
    let mode: ANRMode
    let onChange: @MainActor (ANRMode) -> Void

    var body: some View {
        Card(title: "Noise Cancellation") {
            Picker("Noise Cancellation", selection: Binding(get: { mode }, set: onChange)) {
                ForEach(ANRMode.orderedCases) { option in
                    Text(option.displayName).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
        }
    }
}
