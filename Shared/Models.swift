import Foundation

/// Один "знімок" стану дому. Його показують і застосунок, і віджет.
struct HomeSnapshot: Codable, Equatable {
    var updated: Date
    var cameraName: String?
    var cameraOnline: Bool?
    var plugName: String?
    var plugOnline: Bool?
    var plugOn: Bool?
    var hubOnline: Bool?
    var temperature: Double?
    var humidity: Int?
    var climateBattery: Int?
    var climateName: String?
    var motionDetected: Bool?
    var motionBattery: Int?
    var lastMotion: Date?

    static let demo = HomeSnapshot(
        updated: Date(), cameraName: "Security", cameraOnline: true,
        plugName: "Розетка", plugOnline: true, plugOn: true, hubOnline: true,
        temperature: 22.4, humidity: 47, climateBattery: 82, climateName: "Вітальня",
        motionDetected: false, motionBattery: 91, lastMotion: Date().addingTimeInterval(-12 * 60)
    )
}

struct Credentials: Codable, Equatable {
    var email: String
    var password: String
    var region: String = "eu"   // "eu", "use" або "" для глобального сервера

    static func load() -> Credentials? {
        guard let email = KeychainStore.get("tapo_email"),
              let pass = KeychainStore.get("tapo_pass") else { return nil }
        return Credentials(email: email, password: pass, region: KeychainStore.get("tapo_region") ?? "eu")
    }

    func save() {
        KeychainStore.set(email, for: "tapo_email")
        KeychainStore.set(password, for: "tapo_pass")
        KeychainStore.set(region, for: "tapo_region")
    }

    static func clear() {
        ["tapo_email", "tapo_pass", "tapo_region", "tapo_uuid"].forEach { KeychainStore.remove($0) }
        SharedDefaults.defaults.removeObject(forKey: "tapo_token")
    }
}
