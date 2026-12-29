import Foundation

/// Усе, що вміє застосунок, іде через цей протокол.
/// Якщо Tapo змінить хмарний протокол, достатньо замінити реалізацію (наприклад, на домашній сервер).
protocol TapoProvider {
    func snapshot(previous: HomeSnapshot?) async throws -> HomeSnapshot
    func setPlug(on: Bool) async throws
}

enum TapoError: LocalizedError {
    case badResponse
    case api(Int)
    case noDevice

    var errorDescription: String? {
        switch self {
        case .badResponse: return "Tapo повернув незрозумілу відповідь"
        case .api(let code): return code == -20571
                ? "Пристрій не відповів через хмару Tapo (код -20571)"
                : "Tapo відхилив запит (код \(code))"
        case .noDevice: return "Пристрій не знайдено"
        }
    }
}

/// Неофіційний хмарний доступ до Tapo. Токен кешується, щоб не логінитись щоразу і не впиратися в ліміти.
final class TapoCloud: TapoProvider {
    private let creds: Credentials
    private let tokenKey = "tapo_token"

    init(creds: Credentials) { self.creds = creds }

    private var base: String {
        creds.region.isEmpty ? "https://wap.tplinkcloud.com" : "https://\(creds.region)-wap.tplinkcloud.com"
    }

    // MARK: HTTP

    private func post(_ urlString: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw TapoError.badResponse }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TapoError.badResponse
        }
        return obj
    }

    // MARK: Auth

    private func login() async throws -> String {
        var uuid = KeychainStore.get("tapo_uuid")
        if uuid == nil { uuid = UUID().uuidString; KeychainStore.set(uuid!, for: "tapo_uuid") }
        let res = try await post("\(base)/?locale=en_US", [
            "method": "login",
            "params": [
                "appType": "Tapo_Ios",
                "cloudUserName": creds.email,
                "cloudPassword": creds.password,
                "terminalUUID": uuid!,
            ],
        ])
        let code = res["error_code"] as? Int ?? -1
        guard code == 0, let result = res["result"] as? [String: Any],
              let token = result["token"] as? String else { throw TapoError.api(code) }
        SharedDefaults.defaults.set(token, forKey: tokenKey)
        return token
    }

    private func token(forceNew: Bool = false) async throws -> String {
        if !forceNew, let t = SharedDefaults.defaults.string(forKey: tokenKey) { return t }
        return try await login()
    }

    /// Виконує запит із токеном; якщо токен протух, один раз перелогінюється.
    private func authed(_ make: (String) async throws -> [String: Any]) async throws -> [String: Any] {
        var res = try await make(try await token())
        if (res["error_code"] as? Int ?? 0) != 0 {
            res = try await make(try await token(forceNew: true))
        }
        let code = res["error_code"] as? Int ?? -1
        guard code == 0 else { throw TapoError.api(code) }
        return res
    }

    // MARK: Devices

    private struct Device {
        let id: String
        let url: String
        let name: String
        let type: String
        let online: Bool?
    }

    private func devices() async throws -> [Device] {
        let res = try await authed { t in
            try await self.post("\(self.base)/?token=\(t)", ["method": "getDeviceList"])
        }
        let list = (res["result"] as? [String: Any])?["deviceList"] as? [[String: Any]] ?? []
        return list.compactMap { d in
            guard let id = d["deviceId"] as? String else { return nil }
            let url = d["appServerUrl"] as? String ?? self.base
            let type = "\(d["deviceType"] as? String ?? "") \(d["deviceModel"] as? String ?? "")"
            return Device(id: id, url: url,
                          name: Self.decode(d["alias"] as? String ?? d["deviceName"] as? String ?? ""),
                          type: type, online: Self.isOnline(d))
        }
    }

    private func passthrough(_ dev: Device, method: String, params: [String: Any] = [:]) async throws -> [String: Any] {
        let res = try await authed { t in
            try await self.post("\(dev.url)/?token=\(t)", [
                "method": "passthrough",
                "params": ["deviceId": dev.id, "requestData": ["method": method, "params": params]],
            ])
        }
        let rd = (res["result"] as? [String: Any])?["responseData"]
        if let dict = rd as? [String: Any] { return dict }
        if let str = rd as? String, let data = str.data(using: .utf8),
           let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any] { return dict }
        throw TapoError.badResponse
    }

    private static func decode(_ s: String) -> String {
        guard let d = Data(base64Encoded: s), let str = String(data: d, encoding: .utf8) else { return s }
        return str
    }

    private func matches(_ type: String, _ pattern: String) -> Bool {
        type.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func isOnline(_ d: [String: Any]) -> Bool? {
        for k in ["status", "deviceStatus", "isOnline", "online"] {
            guard let v = d[k] else { continue }
            // Хмара Tapo віддає status 0 навіть для робочих пристроїв (і для роутера),
            // тому 0 вважаємо "невідомо", а не "офлайн".
            if let n = v as? NSNumber { return n.intValue == 1 ? true : nil }
            if let s = v as? String { return ["1", "true", "online"].contains(s.lowercased()) ? true : nil }
        }
        return nil
    }

    private static let secretKeys: Set<String> = [
        "deviceId", "fwId", "hwId", "oemId", "deviceMac", "mac", "ip", "ssid", "token",
        "accountId", "uuid", "latitude", "longitude", "bssid", "parent_device_id", "device_id",
    ]

    private static func mask(_ v: Any) -> Any {
        if let d = v as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, val) in d { out[k] = secretKeys.contains(k) ? "***" : mask(val) }
            return out
        }
        if let a = v as? [Any] { return a.map { mask($0) } }
        return v
    }

    private static func pretty(_ v: Any) -> String {
        guard JSONSerialization.isValidJSONObject(v),
              let data = try? JSONSerialization.data(withJSONObject: v, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else { return "\(v)" }
        return str
    }

    /// Текст для діагностики: що саме повертає Tapo (секретні поля замасковані).
    func diagnostics() async -> String {
        var out = "region: \(creds.region.isEmpty ? "global" : creds.region)\n"
        out += "[локально \(PlugAddress.ip)] "
        do {
            let info = try await local.deviceInfo()
            out += "OK, device_on = \(info["device_on"] ?? "?")\n\n"
        } catch {
            out += "ERROR: \(error.localizedDescription)\n\n"
        }
        do {
            let res = try await authed { t in
                try await self.post("\(self.base)/?token=\(t)", ["method": "getDeviceList"])
            }
            let list = ((res["result"] as? [String: Any])?["deviceList"] as? [[String: Any]]) ?? []
            out += "devices: \(list.count)\n\n"
            for d in list { out += Self.pretty(Self.mask(d)) + "\n\n" }
            for dev in try await devices() where !matches(dev.type, "CAMERA|C[235]\\d\\d") {
                do {
                    let r = try await passthrough(dev, method: "get_device_info")
                    out += "[get_device_info \(dev.name)]\n" + Self.pretty(Self.mask(r)) + "\n\n"
                } catch {
                    out += "[get_device_info \(dev.name)] ERROR: \(error.localizedDescription)\n\n"
                }
            }
        } catch {
            out += "ERROR: \(error.localizedDescription)"
        }
        return out
    }

    // MARK: TapoProvider

    private var local: TapoLocal {
        TapoLocal(host: PlugAddress.ip, email: creds.email, password: creds.password)
    }

    func snapshot(previous: HomeSnapshot?) async throws -> HomeSnapshot {
        var s = HomeSnapshot(updated: Date())
        for d in try await devices() {
            if matches(d.type, "CAMERA|C[235]\\d\\d") {
                s.cameraName = d.name; s.cameraOnline = d.online
                if !CameraAddress.ip.isEmpty {
                    s.cameraOnline = await Reachability.isReachable(host: CameraAddress.ip)
                }
            } else if matches(d.type, "PLUG|P[13]\\d\\d") {
                s.plugName = d.name; s.plugOnline = d.online
                if let info = try? await local.deviceInfo(), let on = info["device_on"] as? Bool {
                    s.plugOn = on
                    s.plugOnline = true
                } else if let r = try? await passthrough(d, method: "get_device_info"),
                          let on = (r["result"] as? [String: Any])?["device_on"] as? Bool {
                    s.plugOn = on
                    if s.plugOnline == nil { s.plugOnline = true }
                }
            } else if matches(d.type, "HUB|H[12]00") {
                s.hubOnline = d.online
                let r = try? await passthrough(d, method: "get_child_device_list", params: ["start_index": 0])
                let children = ((r?["result"] as? [String: Any])?["child_device_list"] as? [[String: Any]]) ?? []
                for c in children {
                    let model = c["model"] as? String ?? ""
                    let battery = (c["battery_percentage"] as? Int) ?? ((c["at_low_battery"] as? Bool) == true ? 10 : nil)
                    if model.range(of: "T31\\d", options: .regularExpression) != nil {
                        s.temperature = (c["current_temp"] as? Double) ?? (c["current_temp"] as? Int).map(Double.init)
                        s.humidity = c["current_humidity"] as? Int
                        s.climateBattery = battery
                        s.climateName = Self.decode(c["nickname"] as? String ?? "")
                    } else if model.contains("T100") {
                        s.motionDetected = c["detected"] as? Bool
                        s.motionBattery = battery
                    }
                }
            }
        }
        s.lastMotion = (s.motionDetected == true) ? Date() : previous?.lastMotion
        return s
    }

    func setPlug(on: Bool) async throws {
        do {
            try await local.setOn(on)
            return
        } catch {
            // не вдома або розетка не відповіла — пробуємо через хмару
        }
        guard let plug = try await devices().first(where: { matches($0.type, "PLUG|P[13]\\d\\d") }) else {
            throw TapoError.noDevice
        }
        _ = try await passthrough(plug, method: "set_device_info", params: ["device_on": on])
    }
}
