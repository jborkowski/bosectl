import AppKit
import SwiftUI

/// Native vertical AppKit `NSSlider` with true Y-axis hit testing (`-10…+10`),
/// first-mouse dragging inside non-activating menu bar panels, and drag protection
/// so external state updates never fight the user's cursor.
struct VerticalSlider: NSViewRepresentable {
    let value: Int
    let range: ClosedRange<Int>
    let accessibilityLabel: String
    let onChange: @MainActor (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(lastReported: value, onChange: onChange)
    }

    func makeNSView(context: Context) -> FirstMouseVerticalSlider {
        let slider = FirstMouseVerticalSlider()
        slider.isVertical = true
        slider.sliderType = .linear
        slider.minValue = Double(range.lowerBound)
        slider.maxValue = Double(range.upperBound)
        slider.doubleValue = Double(value)
        slider.isContinuous = true
        slider.controlSize = .small
        slider.numberOfTickMarks = 5
        slider.allowsTickMarkValuesOnly = false
        slider.setAccessibilityLabel(accessibilityLabel)
        slider.target = context.coordinator
        slider.action = #selector(Coordinator.valueChanged(_:))
        return slider
    }

    func updateNSView(_ slider: FirstMouseVerticalSlider, context: Context) {
        context.coordinator.onChange = onChange
        slider.setAccessibilityLabel(accessibilityLabel)
        if !slider.isDragging {
            slider.minValue = Double(range.lowerBound)
            slider.maxValue = Double(range.upperBound)
            let clamped = Double(min(max(value, range.lowerBound), range.upperBound))
            if slider.doubleValue != clamped {
                slider.doubleValue = clamped
            }
            context.coordinator.lastReported = Int(clamped.rounded())
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var lastReported: Int
        var onChange: @MainActor (Int) -> Void

        init(lastReported: Int, onChange: @escaping @MainActor (Int) -> Void) {
            self.lastReported = lastReported
            self.onChange = onChange
        }

        @objc func valueChanged(_ sender: NSSlider) {
            let stepped = Int(sender.doubleValue.rounded())
            sender.doubleValue = Double(stepped)
            guard stepped != lastReported else { return }
            lastReported = stepped
            onChange(stepped)
        }
    }
}

final class FirstMouseVerticalSlider: NSSlider {
    private(set) var isDragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        isDragging = true
        defer { isDragging = false }
        super.mouseDown(with: event)
    }
}
