import BoseCore
import SwiftUI

struct NoiseControlCard: View {
    let settings: AudioSettingsState
    let accessories: [NoiseAccessory]
    let onChange: @MainActor (AudioSettingsState) -> Void

    var body: some View {
        Card(title: "Noise Control") {
            Toggle(
                "Noise Cancellation",
                isOn: audioBinding(\.ancEnabled, settings: settings, onChange: onChange)
            )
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

            if !accessories.isEmpty {
                HStack(spacing: 8) {
                    ForEach(accessories) { accessory in
                        NoiseAccessoryControl(
                            accessory: accessory,
                            settings: settings,
                            onChange: onChange
                        )
                    }
                }
                .controlSize(.small)
            }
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
}

@MainActor
private func audioBinding<T>(
    _ keyPath: WritableKeyPath<AudioSettingsState, T>,
    settings: AudioSettingsState,
    onChange: @escaping @MainActor (AudioSettingsState) -> Void
) -> Binding<T> {
    Binding(
        get: { settings[keyPath: keyPath] },
        set: { newValue in
            var updated = settings
            updated[keyPath: keyPath] = newValue
            onChange(updated)
        }
    )
}

private struct NoiseAccessoryControl: View {
    let accessory: NoiseAccessory
    let settings: AudioSettingsState
    let onChange: @MainActor (AudioSettingsState) -> Void

    var body: some View {
        HStack(spacing: 0) {
            switch accessory {
            case .spatial:
                Picker("Spatial", selection: audioBinding(\.spatial, settings: settings, onChange: onChange)) {
                    ForEach(SpatialMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            case .windBlock:
                Toggle(
                    "Wind",
                    systemImage: "wind",
                    isOn: audioBinding(\.windBlock, settings: settings, onChange: onChange)
                )
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .help("Wind Block")
            }
        }
    }
}

struct SteppedNoiseControlCard: View {
    let mode: ANRMode
    let onChange: @MainActor (ANRMode) -> Void

    var body: some View {
        Card(title: "Noise Cancellation") {
            Text(mode.displayName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        } content: {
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
