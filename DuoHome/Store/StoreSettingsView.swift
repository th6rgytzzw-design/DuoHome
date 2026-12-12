import SwiftUI

/// Settings › Store: the country for prices, showing only controller games, your Steam account
/// (to mark games you own) and clearing the store caches.
struct StoreSettingsView: View {
    @ObservedObject private var model = StoreModel.shared

    @State private var country = StoreSettings.countryOverride
    @State private var steamID = StoreSettings.steamID
    @State private var steamKey = StoreSettings.steamAPIKey
    @State private var libraryMessage: String?
    @State private var checkingLibrary = false
    @State private var cleared = false

    /// Storefronts people are likely to pick; the phone's region is always offered first.
    private static let countries = ["US", "CA", "GB", "IE", "AU", "NZ", "DE", "FR", "ES", "IT", "NL", "BE", "AT", "CH",
                                    "SE", "NO", "DK", "FI", "PL", "PT", "JP", "KR", "TW", "HK", "SG", "IN", "BR", "MX",
                                    "AR", "CL", "CO", "ZA", "AE", "SA", "TR", "PH", "TH", "MY", "ID", "VN"]

    private func name(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    private var appStoreCount: Int { model.games.values.filter { $0.kind == .appStore }.count }
    private var checkedCount: Int { model.games.values.filter { $0.kind == .appStore && $0.controller != .unknown }.count }
    private var steamCount: Int { model.gfnSteam.count }

    var body: some View {
        Form {
            Section {
                Picker("Country for prices", selection: $country) {
                    Text("Phone's region (\(name(StoreSettings.phoneRegion)))").tag("")
                    ForEach(Self.countries, id: \.self) { code in
                        Text(name(code)).tag(code)
                    }
                }
                .onChange(of: country) { _, newValue in
                    StoreSettings.countryOverride = newValue
                    model.countryChanged()
                }
                Toggle("Show only controller games", isOn: $model.controllerOnly)
            } header: {
                Text("Store")
            } footer: {
                Text("Prices, charts and Steam sales are per country. With “Show only controller games” on, rows show App Store games whose App Store page lists Controller (and Apple's Great With Controllers games), and Steam games with full or partial controller support. Each grid's Filters can show everything.")
            }

            Section {
                TextField("SteamID or profile name", text: $steamID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: steamID) { _, value in StoreSettings.steamID = value }
                SecureField("Steam Web API key", text: $steamKey)
                    .onChange(of: steamKey) { _, value in StoreSettings.steamAPIKey = value }
                Button {
                    checkingLibrary = true
                    libraryMessage = nil
                    Task { @MainActor in
                        if let count = await model.refreshOwned() {
                            libraryMessage = "Found \(count) games on your Steam account."
                        } else if !StoreSettings.hasSteamAccount {
                            libraryMessage = "Add your SteamID and key first."
                        } else {
                            libraryMessage = "Steam didn't answer. Check the key and ID, and that your game details are public (Steam › Privacy settings)."
                        }
                        checkingLibrary = false
                    }
                } label: {
                    Label(checkingLibrary ? "Checking…" : "Check my library", systemImage: "checkmark.circle")
                }
                .disabled(checkingLibrary)
                if let libraryMessage {
                    Text(libraryMessage).font(.footnote).foregroundStyle(.secondary)
                }
                if !model.ownedSteam.isEmpty {
                    LabeledContent("Games you own", value: "\(model.ownedSteam.count)")
                }
            } header: {
                Text("Steam account (optional)")
            } footer: {
                Text("Marks games you own (“In your library”), adds an In Your Library row and a Library filter. Get a key at steamcommunity.com/dev/apikey. Your SteamID is the 17-digit number in your profile's address, or your custom profile name. The key is stored in the iOS Keychain.")
            }

            Section {
                LabeledContent("App Store games seen", value: "\(appStoreCount)")
                LabeledContent("Checked for controllers", value: "\(checkedCount)")
                LabeledContent("Steam games on GeForce NOW", value: steamCount > 0 ? "\(steamCount)" : "Not loaded")
                LabeledContent("Wishlist", value: "\(model.wishlist.count)")
                Button(role: .destructive) {
                    model.clearCaches()
                    cleared = true
                } label: {
                    Label(cleared ? "Cleared" : "Clear the store caches", systemImage: "trash")
                }
            } header: {
                Text("Caches")
            } footer: {
                Text("App Store games are looked up again after a day and checked for controllers again after a week; Steam's prices after a day. Clearing starts both stores fresh (your Wishlist stays).")
            }

            Section {
                Text("The Store reads Apple's and Steam's public pages and feeds, and NVIDIA's GeForce NOW list. None is an official API, so any of them could change; each store shows its own error card, and the other keeps working. Only Steam copies show on the Steam side; GeForce NOW games from Epic, Ubisoft Connect and the EA app could come later. Steam games you don't own can't be played, and buying happens on Steam.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("About these sources")
            }
        }
        .navigationTitle("Store")
        .navigationBarTitleDisplayMode(.inline)
    }
}
