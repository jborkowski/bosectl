import BoseCore
import SwiftData
import SwiftUI

struct ProfilesSectionView: View {
    let device: HeadphoneDevice
    let manager: BoseManager
    @Query private var profiles: [SavedProfile]

    init(device: HeadphoneDevice, manager: BoseManager) {
        self.device = device
        self.manager = manager
        let targetModel = device.model.rawValue
        self._profiles = Query(
            filter: #Predicate<SavedProfile> { $0.modelRaw == targetModel },
            sort: \SavedProfile.sortOrder
        )
    }

    var body: some View {
        ProfileChips(device: device, profiles: profiles, manager: manager)
    }
}

private struct ProfileChips: View {
    let device: HeadphoneDevice
    let profiles: [SavedProfile]
    let manager: BoseManager
    @State private var renaming: SavedProfile?
    @State private var newName = ""

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(profiles) { profile in
                        Button {
                            Task { await manager.applyProfile(profile) }
                        } label: {
                            Label(profile.name, systemImage: profile.symbolName)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .tint(device.matches(profile: profile) ? .accentColor : nil)
                        .contextMenu {
                            Button("Update with Current Settings") {
                                manager.updateProfileFromCurrentSettings(profile)
                            }
                            Button("Rename…") {
                                newName = profile.name
                                renaming = profile
                            }
                            Divider()
                            Button("Delete", role: .destructive) {
                                manager.deleteProfile(profile)
                            }
                        }
                    }

                    Button {
                        guard let created = manager.createProfileFromCurrentSettings() else { return }
                        newName = created.name
                        renaming = created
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
        .alert("Rename Profile", item: $renaming) { profile in
            TextField("Name", text: $newName)
            Button("Rename") {
                manager.renameProfile(profile, to: newName)
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
