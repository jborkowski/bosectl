import BoseCore
import SwiftUI

struct ProfileChips: View {
    let device: HeadphoneDevice
    let profiles: [UserProfile]
    let onApply: @MainActor (UserProfile) -> Void
    let onSaveCurrent: @MainActor (UserProfile?) -> Void
    let onRename: @MainActor (UserProfile) -> Void
    let onDelete: @MainActor (UserProfile) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(profiles) { profile in
                        let isActive = device.matches(profile: profile)
                        Button {
                            onApply(profile)
                        } label: {
                            Label(profile.name, systemImage: profile.symbolName)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .tint(isActive ? .accentColor : nil)
                        .contextMenu {
                            Button("Update with Current Settings") { onSaveCurrent(profile) }
                            Button("Rename…") { onRename(profile) }
                            Divider()
                            Button("Delete", role: .destructive) { onDelete(profile) }
                        }
                    }

                    Button {
                        onSaveCurrent(nil)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .help("Save current settings as a profile")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        }
    }
}
