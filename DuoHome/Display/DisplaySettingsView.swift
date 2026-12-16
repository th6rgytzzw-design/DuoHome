import SwiftUI

/// Settings › Display (Phase 17): the outer display's layout, and a TV or the XREAL One Pro.
struct DisplaySettingsView: View {
    @AppStorage(OuterLayoutChoice.storageKey) private var outerRaw = OuterLayoutChoice.compact.rawValue
    @AppStorage(TVSize.storageKey) private var tvSizeRaw = TVSize.standard.rawValue
    @AppStorage(TVMargin.storageKey) private var tvMarginRaw = TVMargin.small.rawValue
    @ObservedObject private var external = ExternalDisplay.shared

    var body: some View {
        Form {
            Section {
                Picker("Outer display", selection: $outerRaw) {
                    ForEach(OuterLayoutChoice.allCases) { choice in
                        Text(choice.title).tag(choice.rawValue)
                    }
                }
            } header: {
                Text("iPhone Duo")
            } footer: {
                Text("With the Duo closed, the compact layout puts the tabs on a rail at the side, makes the hero cards shorter and shows fewer hints. Folding or unfolding keeps your place.")
            }

            Section {
                if let info = external.info {
                    LabeledContent("Connected", value: info.displayName)
                    LabeledContent("Resolution", value: info.resolutionText)
                    if info.fps > 0 {
                        LabeledContent("Refresh rate", value: "\(info.fps) Hz")
                    }
                } else {
                    LabeledContent("Connected", value: "Nothing")
                }
                Toggle("Use the display for DuoHome", isOn: $external.enabled)
                if external.isConnected && external.enabled {
                    if external.onPhoneInstead {
                        Button("Show DuoHome on \(external.displayName)") { external.showOnDisplay() }
                    } else if external.isShowingOnDisplay {
                        Button("Show DuoHome on the iPhone") { external.showOnPhone() }
                    }
                }
            } header: {
                Text("TV and glasses")
            } footer: {
                Text("Plug in a TV through the dock, connect the XREAL One Pro, or AirPlay to an Apple TV. While DuoHome is in front, it shows its own screen there and the iPhone goes nearly black; tap the iPhone to bring DuoHome back to it. Settings, Manage and Discord open on the iPhone, since the display can't be touched. Turn this off to mirror the iPhone instead.")
            }

            Section {
                Picker("Size", selection: $tvSizeRaw) {
                    ForEach(TVSize.allCases) { size in
                        Text(size.title).tag(size.rawValue)
                    }
                }
                Picker("Edge margin", selection: $tvMarginRaw) {
                    ForEach(TVMargin.allCases) { margin in
                        Text(margin.title).tag(margin.rawValue)
                    }
                }
            } footer: {
                Text("Larger makes everything bigger, for a TV across the room. The edge margin keeps DuoHome clear of the edges on TVs that crop them; the glasses don't need one.")
            }
        }
        .navigationTitle("Display")
        .onAppear { external.refreshInfo() }
    }
}
