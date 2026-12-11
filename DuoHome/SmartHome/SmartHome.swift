import Combine
import Foundation
import HomeKit
import UIKit

/// What a Smart Home tile is.
enum SmartTileKind {
    case scene, light, switchOrOutlet, fan, cover, thermostat, lock, garage, sensor, camera

    var symbol: (on: String, off: String) {
        switch self {
        case .scene: return ("sparkles", "sparkles")
        case .light: return ("lightbulb.fill", "lightbulb")
        case .switchOrOutlet: return ("power.circle.fill", "power.circle")
        case .fan: return ("fan.fill", "fan")
        case .cover: return ("blinds.vertical.open", "blinds.vertical.closed")
        case .thermostat: return ("thermometer.medium", "thermometer.medium")
        case .lock: return ("lock.open.fill", "lock.fill")
        case .garage: return ("door.garage.open", "door.garage.closed")
        case .sensor: return ("sensor.fill", "sensor")
        case .camera: return ("video.fill", "video")
        }
    }
}

/// One tile on the Smart Home tab: a scene, a camera, or one service of an accessory (a light,
/// an outlet, a sensor…). Accessories with several services (a power strip) get one tile each.
struct SmartTile: Identifiable {
    let id: UUID
    let kind: SmartTileKind
    let name: String
    let roomName: String
    let service: HMService?
    let accessory: HMAccessory?
    let actionSet: HMActionSet?

    var camera: HMCameraProfile? { accessory?.cameraProfiles?.first }
    var isReachable: Bool { accessory?.isReachable ?? true }
}

/// A scene in Settings' movie mode pickers.
struct SceneOption: Identifiable, Hashable {
    let id: String
    let name: String
}

/// A tab in Smart Home: Scenes, a room, or Cameras.
struct SmartGroup: Identifiable {
    let id: String
    let title: String
    let tiles: [SmartTile]
}

/// Apple Home in DuoHome (Phase 11): rooms, accessories, scenes and cameras through HomeKit,
/// plus movie mode.
///
/// HomeKit needs the `com.apple.developer.homekit` entitlement in the app's signature, and the
/// sideloading tool has to keep it. `check` (Settings › Smart Home) says whether it did, so
/// the manager is only started when the entitlement is there (or you ask to try anyway).
final class SmartHome: NSObject, ObservableObject {
    static let shared = SmartHome()

    @Published private(set) var homes: [HMHome] = []
    @Published private(set) var authorization: HMHomeManagerAuthorizationStatus = []
    /// Set once HomeKit has answered (homes loaded, even if there are none).
    @Published private(set) var loaded = false
    @Published private(set) var started = false
    /// Bumped whenever a value, name or reachability changes, so views redraw.
    @Published private(set) var revision = 0
    @Published private(set) var lastError: String?
    /// The home the tab shows (by ID); the first home when unset.
    @Published var selectedHomeID: String? {
        didSet { UserDefaults.standard.set(selectedHomeID, forKey: Keys.home) }
    }

    private var manager: HMHomeManager?
    /// Values written but not confirmed yet, so the tile shows them straight away.
    private var pending: [UUID: Any] = [:]
    private var writeTasks: [UUID: Task<Void, Never>] = [:]

    private enum Keys {
        static let home = "smartHome.home"
    }

    private override init() {
        selectedHomeID = UserDefaults.standard.string(forKey: Keys.home)
        super.init()
    }

    var home: HMHome? {
        homes.first { $0.uniqueIdentifier.uuidString == selectedHomeID } ?? homes.first
    }

    var isAuthorized: Bool { authorization.contains(.authorized) }

    // MARK: Starting

    /// Starts HomeKit (this is what shows iOS's permission prompt the first time). Skipped when
    /// the app's signature plainly lacks the HomeKit entitlement, unless `force`.
    func start(force: Bool = false) {
        guard manager == nil else { return }
        // The tab shows why instead (SmartHomeUnavailableCard).
        if !force, HomeKitCheck.signatureHasHomeKit() == false { return }
        let manager = HMHomeManager()
        manager.delegate = self
        self.manager = manager
        started = true
        authorization = manager.authorizationStatus
    }

    /// Movie mode needs HomeKit as soon as something plays; start it at launch if it's set up.
    func startForMovieModeIfNeeded() {
        if MovieMode.shared.isSetUp { start() }
    }

    // MARK: Groups and tiles

    /// Scenes, then each room with something in it, then Cameras.
    func groups() -> [SmartGroup] {
        guard let home else { return [] }
        var result: [SmartGroup] = []
        let scenes = home.actionSets
            .filter { $0.actionSetType != HMActionSetTypeTriggerOwned }
            .sorted { Self.sceneOrder($0) < Self.sceneOrder($1) }
            .map { SmartTile(id: $0.uniqueIdentifier, kind: .scene, name: $0.name, roomName: "", service: nil,
                             accessory: nil, actionSet: $0) }
        if !scenes.isEmpty { result.append(SmartGroup(id: "scenes", title: "Scenes", tiles: scenes)) }

        let defaultRoom = home.roomForEntireHome()
        var rooms = home.rooms
        rooms.append(defaultRoom)
        var cameras: [SmartTile] = []
        for room in rooms {
            let accessories = room.accessories.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            var tiles: [SmartTile] = []
            for accessory in accessories {
                let made = Self.tiles(for: accessory, roomName: room.name)
                tiles += made
                cameras += made.filter { $0.kind == .camera }
            }
            if !tiles.isEmpty {
                result.append(SmartGroup(id: room.uniqueIdentifier.uuidString, title: room.name, tiles: tiles))
            }
        }
        if !cameras.isEmpty { result.append(SmartGroup(id: "cameras", title: "Cameras", tiles: cameras)) }
        return result
    }

    private static func sceneOrder(_ set: HMActionSet) -> (Int, String) {
        // Apple's built-in scenes first (Good Morning, Arrive Home, Leave Home, Good Night).
        let builtIn = [HMActionSetTypeWakeUp, HMActionSetTypeHomeArrival, HMActionSetTypeHomeDeparture, HMActionSetTypeSleep]
        return (builtIn.firstIndex(of: set.actionSetType) ?? builtIn.count, set.name.lowercased())
    }

    private static let serviceKinds: [String: SmartTileKind] = [
        HMServiceTypeLightbulb: .light,
        HMServiceTypeSwitch: .switchOrOutlet,
        HMServiceTypeOutlet: .switchOrOutlet,
        HMServiceTypeFan: .fan,
        HMServiceTypeAirPurifier: .fan,
        HMServiceTypeWindowCovering: .cover,
        HMServiceTypeThermostat: .thermostat,
        HMServiceTypeHeaterCooler: .thermostat,
        HMServiceTypeLockMechanism: .lock,
        HMServiceTypeGarageDoorOpener: .garage,
        HMServiceTypeTemperatureSensor: .sensor,
        HMServiceTypeHumiditySensor: .sensor,
        HMServiceTypeMotionSensor: .sensor,
        HMServiceTypeContactSensor: .sensor,
        HMServiceTypeOccupancySensor: .sensor,
        HMServiceTypeLeakSensor: .sensor,
        HMServiceTypeSmokeSensor: .sensor,
        HMServiceTypeCarbonMonoxideSensor: .sensor,
        HMServiceTypeLightSensor: .sensor,
        HMServiceTypeAirQualitySensor: .sensor
    ]

    private static func tiles(for accessory: HMAccessory, roomName: String) -> [SmartTile] {
        var tiles: [SmartTile] = []
        if accessory.cameraProfiles?.isEmpty == false {
            tiles.append(SmartTile(id: accessory.uniqueIdentifier, kind: .camera,
                                   name: shortName(accessory.name, room: roomName), roomName: roomName,
                                   service: nil, accessory: accessory, actionSet: nil))
        }
        let services = accessory.services.filter { serviceKinds[$0.serviceType] != nil }
        for service in services {
            guard let kind = serviceKinds[service.serviceType] else { continue }
            // One service: the accessory's name. Several: each service's own name.
            let raw = services.count == 1 || service.name.isEmpty ? accessory.name : service.name
            tiles.append(SmartTile(id: service.uniqueIdentifier, kind: kind, name: shortName(raw, room: roomName),
                                   roomName: roomName, service: service, accessory: accessory, actionSet: nil))
        }
        return tiles
    }

    /// "Bedroom Lamp" in the Bedroom is just "Lamp", like the Home app.
    private static func shortName(_ name: String, room: String) -> String {
        let prefix = room + " "
        guard !room.isEmpty, name.count > prefix.count, name.lowercased().hasPrefix(prefix.lowercased()) else { return name }
        return String(name.dropFirst(prefix.count))
    }

    // MARK: Reading values

    func characteristic(_ type: String, of tile: SmartTile) -> HMCharacteristic? {
        tile.service?.characteristics.first { $0.characteristicType == type }
    }

    /// The value shown: a write in flight, or HomeKit's latest.
    func value(_ characteristic: HMCharacteristic?) -> Any? {
        guard let characteristic else { return nil }
        return pending[characteristic.uniqueIdentifier] ?? characteristic.value
    }

    private func number(_ characteristic: HMCharacteristic?) -> Double? {
        switch value(characteristic) {
        case let number as NSNumber: return number.doubleValue
        case let bool as Bool: return bool ? 1 : 0
        default: return nil
        }
    }

    /// On or off, for things that can be.
    func isOn(_ tile: SmartTile) -> Bool? {
        switch tile.kind {
        case .light, .switchOrOutlet:
            return number(characteristic(HMCharacteristicTypePowerState, of: tile)).map { $0 > 0 }
        case .fan:
            let active = characteristic(HMCharacteristicTypeActive, of: tile) ?? characteristic(HMCharacteristicTypePowerState, of: tile)
            return number(active).map { $0 > 0 }
        case .cover:
            return number(characteristic(HMCharacteristicTypeCurrentPosition, of: tile)).map { $0 > 0 }
        case .lock:
            // 1 is secured: "on" means unlocked here, to light the tile like the Home app.
            return number(characteristic(HMCharacteristicTypeCurrentLockMechanismState, of: tile)).map { $0 != 1 }
        case .garage:
            return number(characteristic(HMCharacteristicTypeCurrentDoorState, of: tile)).map { $0 != 1 }
        case .sensor:
            return sensorAlert(tile)
        case .thermostat:
            return number(characteristic(HMCharacteristicTypeCurrentHeatingCooling, of: tile)).map { $0 > 0 }
        case .scene, .camera:
            return nil
        }
    }

    /// 0…1 for whatever ←/→ changes: brightness, fan speed, blind position.
    func level(_ tile: SmartTile) -> Double? {
        guard let characteristic = levelCharacteristic(tile), let value = number(characteristic) else { return nil }
        let (low, high, _) = range(of: characteristic)
        return high > low ? min(max((value - low) / (high - low), 0), 1) : nil
    }

    private func levelCharacteristic(_ tile: SmartTile) -> HMCharacteristic? {
        switch tile.kind {
        case .light: return characteristic(HMCharacteristicTypeBrightness, of: tile)
        case .fan: return characteristic(HMCharacteristicTypeRotationSpeed, of: tile)
        case .cover: return characteristic(HMCharacteristicTypeTargetPosition, of: tile)
        case .thermostat:
            return characteristic(HMCharacteristicTypeTargetTemperature, of: tile)
                ?? characteristic(HMCharacteristicTypeHeatingThreshold, of: tile)
        default: return nil
        }
    }

    private func range(of characteristic: HMCharacteristic) -> (Double, Double, Double) {
        let metadata = characteristic.metadata
        let low = metadata?.minimumValue?.doubleValue ?? 0
        let high = metadata?.maximumValue?.doubleValue ?? 100
        let step = metadata?.stepValue?.doubleValue ?? 1
        return (low, high, step > 0 ? step : 1)
    }

    /// What the tile says: "On · 60%", "Off", "21°", "Open", "Locked", "Motion", "No response".
    func status(_ tile: SmartTile) -> String {
        if tile.kind == .scene {
            let count = tile.actionSet?.actions.count ?? 0
            return count == 1 ? "1 action" : "\(count) actions"
        }
        if !tile.isReachable { return "No response" }
        switch tile.kind {
        case .light, .switchOrOutlet, .fan:
            guard let on = isOn(tile) else { return "—" }
            if on, tile.kind != .switchOrOutlet, let fraction = self.level(tile) { return "On · \(Int((fraction * 100).rounded()))%" }
            return on ? "On" : "Off"
        case .cover:
            let position = number(characteristic(HMCharacteristicTypeCurrentPosition, of: tile))
            guard let position else { return "—" }
            if position <= 0 { return "Closed" }
            if position >= 100 { return "Open" }
            return "\(Int(position))% open"
        case .thermostat:
            let current = number(characteristic(HMCharacteristicTypeCurrentTemperature, of: tile))
            let target = levelCharacteristic(tile).flatMap { number($0) }
            let parts = [current.map { Self.temperature($0) }, target.map { "set to " + Self.temperature($0) }].compactMap { $0 }
            return parts.isEmpty ? "—" : parts.joined(separator: " · ")
        case .lock:
            switch number(characteristic(HMCharacteristicTypeCurrentLockMechanismState, of: tile)) {
            case 0?: return "Unlocked"
            case 1?: return "Locked"
            case 2?: return "Jammed"
            default: return "—"
            }
        case .garage:
            switch number(characteristic(HMCharacteristicTypeCurrentDoorState, of: tile)) {
            case 0?: return "Open"
            case 1?: return "Closed"
            case 2?: return "Opening"
            case 3?: return "Closing"
            case 4?: return "Stopped"
            default: return "—"
            }
        case .sensor:
            return sensorText(tile)
        case .camera:
            return "Camera"
        case .scene:
            return ""
        }
    }

    private func sensorText(_ tile: SmartTile) -> String {
        guard let service = tile.service else { return "—" }
        switch service.serviceType {
        case HMServiceTypeTemperatureSensor:
            return number(characteristic(HMCharacteristicTypeCurrentTemperature, of: tile)).map { Self.temperature($0) } ?? "—"
        case HMServiceTypeHumiditySensor:
            return number(characteristic(HMCharacteristicTypeCurrentRelativeHumidity, of: tile)).map { "\(Int($0.rounded()))% humidity" } ?? "—"
        case HMServiceTypeLightSensor:
            return number(characteristic(HMCharacteristicTypeCurrentLightLevel, of: tile)).map { "\(Int($0.rounded())) lux" } ?? "—"
        case HMServiceTypeMotionSensor:
            return sensorAlert(tile) == true ? "Motion" : "No motion"
        case HMServiceTypeOccupancySensor:
            return sensorAlert(tile) == true ? "Occupied" : "Not occupied"
        case HMServiceTypeContactSensor:
            return sensorAlert(tile) == true ? "Open" : "Closed"
        case HMServiceTypeLeakSensor:
            return sensorAlert(tile) == true ? "Leak!" : "Dry"
        case HMServiceTypeSmokeSensor, HMServiceTypeCarbonMonoxideSensor:
            return sensorAlert(tile) == true ? "Detected!" : "Clear"
        default:
            return "Sensor"
        }
    }

    private func sensorAlert(_ tile: SmartTile) -> Bool? {
        guard let service = tile.service else { return nil }
        let type: String
        switch service.serviceType {
        case HMServiceTypeMotionSensor: type = HMCharacteristicTypeMotionDetected
        case HMServiceTypeOccupancySensor: type = HMCharacteristicTypeOccupancyDetected
        case HMServiceTypeContactSensor: type = HMCharacteristicTypeContactState   // 1 = not in contact (open)
        case HMServiceTypeLeakSensor: type = HMCharacteristicTypeLeakDetected
        case HMServiceTypeSmokeSensor: type = HMCharacteristicTypeSmokeDetected
        case HMServiceTypeCarbonMonoxideSensor: type = HMCharacteristicTypeCarbonMonoxideDetected
        default: return nil
        }
        return number(characteristic(type, of: tile)).map { $0 > 0 }
    }

    /// HomeKit works in °C; this shows °F where the phone does.
    static func temperature(_ celsius: Double) -> String {
        let formatter = MeasurementFormatter()
        formatter.numberFormatter.maximumFractionDigits = 1
        formatter.unitStyle = .short
        return formatter.string(from: Measurement(value: celsius, unit: UnitTemperature.celsius))
    }

    /// Whether ←/→ does anything on this tile.
    func canAdjust(_ tile: SmartTile) -> Bool {
        tile.isReachable && levelCharacteristic(tile).map(isWritable) == true
    }

    /// Whether A does anything on this tile.
    func canToggle(_ tile: SmartTile) -> Bool {
        switch tile.kind {
        case .scene, .camera: return true
        case .light, .switchOrOutlet:
            return tile.isReachable && characteristic(HMCharacteristicTypePowerState, of: tile).map(isWritable) == true
        case .fan:
            let active = characteristic(HMCharacteristicTypeActive, of: tile) ?? characteristic(HMCharacteristicTypePowerState, of: tile)
            return tile.isReachable && active.map(isWritable) == true
        case .cover:
            return tile.isReachable && characteristic(HMCharacteristicTypeTargetPosition, of: tile).map(isWritable) == true
        case .thermostat, .lock, .garage, .sensor:
            return false
        }
    }

    private func isWritable(_ characteristic: HMCharacteristic) -> Bool {
        characteristic.properties.contains(HMCharacteristicPropertyWritable)
    }

    // MARK: Changing things

    /// A: on/off, open/close, run a scene. Returns a message for the toast when it can't.
    @discardableResult
    func toggle(_ tile: SmartTile) -> String? {
        switch tile.kind {
        case .scene:
            guard let set = tile.actionSet, let home else { return nil }
            run(set, in: home)
            return nil
        case .light, .switchOrOutlet:
            guard let power = characteristic(HMCharacteristicTypePowerState, of: tile), canToggle(tile) else {
                return unavailable(tile)
            }
            write(!(isOn(tile) ?? false), to: power)
        case .fan:
            if let active = characteristic(HMCharacteristicTypeActive, of: tile), isWritable(active) {
                write((isOn(tile) ?? false) ? 0 : 1, to: active)
            } else if let power = characteristic(HMCharacteristicTypePowerState, of: tile), isWritable(power) {
                write(!(isOn(tile) ?? false), to: power)
            } else {
                return unavailable(tile)
            }
        case .cover:
            guard let target = characteristic(HMCharacteristicTypeTargetPosition, of: tile), canToggle(tile) else {
                return unavailable(tile)
            }
            write((isOn(tile) ?? false) ? 0 : 100, to: target)
        case .lock, .garage:
            return "Open the Home app to unlock doors and garages."
        case .thermostat:
            return "← → changes the temperature."
        case .sensor:
            return nil
        case .camera:
            return nil
        }
        return nil
    }

    private func unavailable(_ tile: SmartTile) -> String {
        tile.isReachable ? "\(tile.name) can't be changed from here." : "\(tile.name) isn't responding."
    }

    /// ←/→: brightness, fan speed or blind position by 10%, temperature by half a degree.
    @discardableResult
    func adjust(_ tile: SmartTile, by direction: Int) -> Bool {
        guard canAdjust(tile), let characteristic = levelCharacteristic(tile) else { return false }
        let (low, high, step) = range(of: characteristic)
        let current = number(characteristic) ?? low
        let amount = tile.kind == .thermostat ? max(step, 0.5) : max((high - low) / 10, step)
        var next = min(max(current + Double(direction) * amount, low), high)
        next = (next / step).rounded() * step
        guard next != current else { return false }
        // Dimming a light that's off turns it on (and to 0 turns it off), like the Home app.
        if tile.kind == .light, let power = self.characteristic(HMCharacteristicTypePowerState, of: tile) {
            let on = isOn(tile) ?? false
            if next > low && !on { write(true, to: power) }
            if next <= low && on { write(false, to: power); return true }
        }
        if tile.kind == .thermostat {
            write(next, to: characteristic)
        } else {
            write(Int(next.rounded()), to: characteristic)
        }
        return true
    }

    /// Shows the value straight away and sends it after a short pause, so a run of presses
    /// becomes one write.
    private func write(_ value: Any, to characteristic: HMCharacteristic) {
        let id = characteristic.uniqueIdentifier
        pending[id] = value
        revision += 1
        writeTasks[id]?.cancel()
        writeTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled, let self else { return }
            characteristic.writeValue(value) { [weak self] error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    // Only clear it if nothing newer was written meanwhile.
                    if let latest = self.pending[id], String(describing: latest) == String(describing: value) {
                        self.pending[id] = nil
                    }
                    if let error { self.lastError = "\(characteristic.service?.accessory?.name ?? "It") didn't respond: \(error.localizedDescription)" }
                    self.revision += 1
                }
            }
        }
    }

    func run(_ actionSet: HMActionSet, in home: HMHome, completion: ((Error?) -> Void)? = nil) {
        home.executeActionSet(actionSet) { [weak self] error in
            DispatchQueue.main.async {
                if let error { self?.lastError = "\(actionSet.name) didn't finish: \(error.localizedDescription)" }
                self?.revision += 1
                completion?(error)
            }
        }
    }

    /// A scene by its ID, in any home.
    func actionSet(withID id: String) -> (HMActionSet, HMHome)? {
        for home in homes {
            if let set = home.actionSets.first(where: { $0.uniqueIdentifier.uuidString == id }) { return (set, home) }
        }
        return nil
    }

    /// Every scene, for Settings' pickers.
    var allScenes: [SceneOption] {
        let several = homes.count > 1
        return homes.flatMap { home in
            home.actionSets
                .filter { $0.actionSetType != HMActionSetTypeTriggerOwned }
                .map { SceneOption(id: $0.uniqueIdentifier.uuidString, name: several ? "\($0.name) (\(home.name))" : $0.name) }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Keeping values fresh

    /// Reads every value and asks to be told about changes.
    private func watch(_ home: HMHome) {
        home.delegate = self
        for accessory in home.accessories {
            accessory.delegate = self
            for service in accessory.services where Self.serviceKinds[service.serviceType] != nil {
                for characteristic in service.characteristics {
                    let properties = characteristic.properties
                    if properties.contains(HMCharacteristicPropertyReadable) {
                        characteristic.readValue { [weak self] _ in
                            DispatchQueue.main.async { self?.revision += 1 }
                        }
                    }
                    if properties.contains(HMCharacteristicPropertySupportsEventNotification) {
                        characteristic.enableNotification(true) { _ in }
                    }
                }
            }
        }
    }

    /// Reads every value again (X on the tab).
    func refresh() {
        homes.forEach(watch)
    }

    // MARK: Summary for the check

    var summary: String {
        guard loaded else { return started ? "Waiting for HomeKit…" : "Not started" }
        guard !homes.isEmpty else { return "No homes (or HomeKit gave DuoHome none)" }
        return homes.map { home in
            let cameras = home.accessories.filter { $0.cameraProfiles?.isEmpty == false }.count
            let scenes = home.actionSets.filter { $0.actionSetType != HMActionSetTypeTriggerOwned }.count
            return "\(home.name): \(home.rooms.count) rooms, \(home.accessories.count) accessories, \(scenes) scenes, \(cameras) cameras"
        }.joined(separator: "\n")
    }
}

// MARK: - HomeKit delegates

extension SmartHome: HMHomeManagerDelegate, HMHomeDelegate, HMAccessoryDelegate {
    func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        homes = manager.homes
        loaded = true
        authorization = manager.authorizationStatus
        homes.forEach(watch)
        revision += 1
        MovieMode.shared.homesLoaded()
    }

    func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        authorization = status
        revision += 1
    }

    func homeManager(_ manager: HMHomeManager, didAdd home: HMHome) {
        homes = manager.homes
        watch(home)
    }

    func homeManager(_ manager: HMHomeManager, didRemove home: HMHome) {
        homes = manager.homes
    }

    func home(_ home: HMHome, didAdd accessory: HMAccessory) { watch(home); revision += 1 }
    func home(_ home: HMHome, didRemove accessory: HMAccessory) { revision += 1 }
    func home(_ home: HMHome, didAdd room: HMRoom) { revision += 1 }
    func home(_ home: HMHome, didRemove room: HMRoom) { revision += 1 }
    func home(_ home: HMHome, didUpdateNameFor room: HMRoom) { revision += 1 }
    func home(_ home: HMHome, didAdd actionSet: HMActionSet) { revision += 1 }
    func home(_ home: HMHome, didRemove actionSet: HMActionSet) { revision += 1 }
    func home(_ home: HMHome, didUpdateNameFor actionSet: HMActionSet) { revision += 1 }
    func home(_ home: HMHome, didUpdate room: HMRoom, for accessory: HMAccessory) { revision += 1 }

    func accessory(_ accessory: HMAccessory, service: HMService, didUpdateValueFor characteristic: HMCharacteristic) {
        revision += 1
    }

    func accessoryDidUpdateReachability(_ accessory: HMAccessory) { revision += 1 }
    func accessoryDidUpdateName(_ accessory: HMAccessory) { revision += 1 }
    func accessoryDidUpdateServices(_ accessory: HMAccessory) { revision += 1 }
}

// MARK: - The quick HomeKit test

/// Settings › Smart Home › HomeKit check: whether this copy of DuoHome can use HomeKit after
/// sideloading. Three things have to line up: the app's own signature carries the
/// `com.apple.developer.homekit` entitlement, the provisioning profile the sideloading tool
/// made allows it, and you allow DuoHome in iOS's HomeKit privacy settings.
enum HomeKitCheck {
    static let entitlement = "com.apple.developer.homekit"

    /// The entitlement in the running app's signature: true, false, or nil if iOS won't say.
    /// (Uses Security's SecTask functions, which iOS has but doesn't publish.)
    static func signatureHasHomeKit() -> Bool? {
        guard let value = signatureValue(entitlement) else {
            // No value at all: missing, unless the lookup itself isn't available.
            return lookupAvailable ? false : nil
        }
        return (value as? Bool) ?? ((value as? NSNumber)?.boolValue ?? false)
    }

    /// The same, worked out once (the signature doesn't change while DuoHome runs).
    static let inThisCopy: Bool? = signatureHasHomeKit()

    /// The team the signature names (`com.apple.developer.team-identifier`), if any.
    static var signatureTeam: String? { signatureValue("com.apple.developer.team-identifier") as? String }

    private typealias CreateFromSelf = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias CopyValue = @convention(c) (AnyObject, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<AnyObject>?

    private static let functions: (CreateFromSelf, CopyValue)? = {
        let handle = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        guard let create = dlsym(handle, "SecTaskCreateFromSelf"),
              let copy = dlsym(handle, "SecTaskCopyValueForEntitlement") else { return nil }
        return (unsafeBitCast(create, to: CreateFromSelf.self), unsafeBitCast(copy, to: CopyValue.self))
    }()

    static var lookupAvailable: Bool { functions != nil }

    private static func signatureValue(_ key: String) -> Any? {
        guard let functions, let task = functions.0(nil)?.takeRetainedValue() else { return nil }
        return functions.1(task, key as CFString, nil)?.takeRetainedValue()
    }

    struct Profile {
        var name: String?
        var team: String?
        var expires: Date?
        var allowsHomeKit: Bool
    }

    /// The provisioning profile the sideloading tool put in the app (`embedded.mobileprovision`).
    static func profile() -> Profile? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound),
                                                                      format: nil) as? [String: Any] else { return nil }
        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        let homeKit = (entitlements[entitlement] as? Bool) ?? ((entitlements[entitlement] as? NSNumber)?.boolValue ?? false)
        return Profile(name: plist["Name"] as? String, team: plist["TeamName"] as? String,
                       expires: plist["ExpirationDate"] as? Date, allowsHomeKit: homeKit)
    }
}

// MARK: - Movie mode

/// Runs a scene when something starts playing in Watch (a movie or show, and Live TV full
/// screen if you like), and another when it stops. A short wait before the "stopped" scene means
/// going straight into the next episode doesn't flash the lights.
final class MovieMode: ObservableObject {
    static let shared = MovieMode()

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Keys.enabled) } }
    /// The scenes' IDs ("" for none).
    @Published var startScene: String { didSet { defaults.set(startScene, forKey: Keys.start) } }
    @Published var stopScene: String { didSet { defaults.set(stopScene, forKey: Keys.stop) } }
    @Published var includesLiveTV: Bool { didSet { defaults.set(includesLiveTV, forKey: Keys.liveTV) } }
    @Published private(set) var lastRun: String?

    private let defaults = UserDefaults.standard
    private var playing: Set<String> = []
    private var stopTask: Task<Void, Never>?
    /// The start scene has run for this stretch of watching.
    private var startedScene = false
    /// Something started before HomeKit had loaded the homes.
    private var waitingForHomes = false

    private enum Keys {
        static let enabled = "movieMode.enabled"
        static let start = "movieMode.start"
        static let stop = "movieMode.stop"
        static let liveTV = "movieMode.liveTV"
    }

    /// How long after playback stops the "stopped" scene runs.
    static let stopDelay: UInt64 = 6

    private init() {
        enabled = defaults.bool(forKey: Keys.enabled)
        startScene = defaults.string(forKey: Keys.start) ?? ""
        stopScene = defaults.string(forKey: Keys.stop) ?? ""
        includesLiveTV = defaults.object(forKey: Keys.liveTV) as? Bool ?? true
    }

    var isSetUp: Bool { enabled && (!startScene.isEmpty || !stopScene.isEmpty) }

    enum Source: String {
        case video, liveTV
    }

    func started(_ source: Source) {
        guard isSetUp, source != .liveTV || includesLiveTV else { return }
        let wasIdle = playing.isEmpty
        playing.insert(source.rawValue)
        stopTask?.cancel()
        stopTask = nil
        guard wasIdle, !startedScene else { return }
        startedScene = true
        run(startScene, label: "Movie mode on")
    }

    func stopped(_ source: Source) {
        guard playing.remove(source.rawValue) != nil, playing.isEmpty else { return }
        stopTask?.cancel()
        stopTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.stopDelay * 1_000_000_000)
            guard !Task.isCancelled, let self, self.playing.isEmpty else { return }
            self.startedScene = false
            self.run(self.stopScene, label: "Movie mode off")
        }
    }

    func homesLoaded() {
        guard waitingForHomes else { return }
        waitingForHomes = false
        if !playing.isEmpty { run(startScene, label: "Movie mode on") }
    }

    private func run(_ sceneID: String, label: String) {
        guard !sceneID.isEmpty else { return }
        let smartHome = SmartHome.shared
        smartHome.start()
        guard smartHome.loaded else {
            waitingForHomes = true
            return
        }
        guard let (set, home) = smartHome.actionSet(withID: sceneID) else {
            lastRun = "\(label): the scene wasn't found (was it deleted in the Home app?)"
            return
        }
        smartHome.run(set, in: home) { [weak self] error in
            let time = Date().formatted(date: .omitted, time: .shortened)
            self?.lastRun = error == nil ? "\(label): ran \(set.name) at \(time)" : "\(label): \(set.name) didn't finish"
        }
    }
}
