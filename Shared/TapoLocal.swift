import Foundation
import CryptoKit
import CommonCrypto
import Network

/// IP розетки у домашній мережі (Tapo → розетка → Інформація про пристрій).
enum PlugAddress {
    static let key = "plug_ip"
    static var ip: String {
        SharedDefaults.defaults.string(forKey: key) ?? "192.168.1.11"
    }
    static func set(_ value: String) {
        SharedDefaults.defaults.set(value.trimmingCharacters(in: .whitespaces), forKey: key)
    }
}

enum LocalError: LocalizedError {
    case http(Int, String)
    case handshake
    case auth
    case crypto
    case json

    var errorDescription: String? {
        switch self {
        case .http(let c, let p): return "Розетка відповіла HTTP \(c) на \(p)"
        case .handshake: return "Незрозуміла відповідь розетки при з'єднанні"
        case .auth: return "Розетка не прийняла email/пароль Tapo"
        case .crypto: return "Помилка шифрування"
        case .json: return "Незрозуміла відповідь розетки"
        }
    }
}

/// Пряме керування розеткою по Wi-Fi (протокол KLAP). Працює лише у домашній мережі.
/// Логін і пароль ті самі, що й в акаунті Tapo.
final class TapoLocal {
    private let host: String
    private let email: String
    private let password: String
    private let http: URLSession

    init(host: String, email: String, password: String) {
        self.host = host
        self.email = email
        self.password = password
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        self.http = URLSession(configuration: cfg)
    }

    // MARK: Hashes

    private func sha256(_ d: Data) -> Data { Data(SHA256.hash(data: d)) }
    private func sha1(_ d: Data) -> Data { Data(Insecure.SHA1.hash(data: d)) }
    private func md5(_ d: Data) -> Data { Data(Insecure.MD5.hash(data: d)) }

    private func post(_ path: String, body: Data, cookie: String?) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: "http://\(host)\(path)") else { throw LocalError.handshake }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        if let cookie { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        let (data, resp) = try await http.data(for: req)
        guard let r = resp as? HTTPURLResponse else { throw LocalError.handshake }
        return (data, r)
    }

    // MARK: AES

    private func aes(_ data: Data, key: Data, iv: Data, encrypt: Bool) throws -> Data {
        var out = Data(count: data.count + kCCBlockSizeAES128)
        let outCapacity = out.count
        var moved = 0
        let status = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { inPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyPtr.baseAddress, key.count,
                                ivPtr.baseAddress,
                                inPtr.baseAddress, data.count,
                                outPtr.baseAddress, outCapacity,
                                &moved)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw LocalError.crypto }
        out.removeSubrange(moved...)
        return out
    }

    // MARK: Session

    private struct Session {
        let key: Data
        let ivBase: Data
        var seq: Int32
        let sig: Data
        let cookie: String
    }

    private func handshake() async throws -> Session {
        let localSeed = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        let (d1, r1) = try await post("/app/handshake1", body: localSeed, cookie: nil)
        guard r1.statusCode == 200 else { throw LocalError.http(r1.statusCode, "handshake1") }
        guard d1.count == 48 else { throw LocalError.handshake }
        let remoteSeed = d1.prefix(16)
        let serverHash = d1.suffix(32)

        var cookie = ""
        if let sc = r1.value(forHTTPHeaderField: "Set-Cookie") {
            cookie = String(sc.split(separator: ";").first ?? "")
        }

        // Різні прошивки хешують по-різному, тому перебираємо варіанти і звіряємо з відповіддю розетки.
        let users = Array(Set([email, email.lowercased()]))
        var found: (auth: Data, v2: Bool)?
        outer: for u in users {
            let ud = Data(u.utf8), pd = Data(password.utf8)
            let candidates = [
                sha256(sha1(ud) + sha1(pd)),
                md5(md5(ud) + md5(pd)),
            ]
            for auth in candidates {
                if sha256(localSeed + auth) == serverHash { found = (auth, false); break outer }
                if sha256(localSeed + remoteSeed + auth) == serverHash { found = (auth, true); break outer }
            }
        }
        guard let found else { throw LocalError.auth }

        let h2 = found.v2
            ? sha256(remoteSeed + localSeed + found.auth)
            : sha256(remoteSeed + found.auth)
        let (_, r2) = try await post("/app/handshake2", body: h2, cookie: cookie)
        guard r2.statusCode == 200 else { throw LocalError.http(r2.statusCode, "handshake2") }

        let tail = localSeed + remoteSeed + found.auth
        let key = sha256(Data("lsk".utf8) + tail).prefix(16)
        let ivFull = sha256(Data("iv".utf8) + tail)
        let sig = sha256(Data("ldk".utf8) + tail).prefix(28)
        let seq = ivFull.suffix(4).reduce(Int32(0)) { ($0 << 8) | Int32($1) }
        return Session(key: Data(key), ivBase: Data(ivFull.prefix(12)), seq: seq, sig: Data(sig), cookie: cookie)
    }

    // MARK: Request

    /// Одна команда: з'єднання → запит → відповідь.
    func request(_ method: String, params: [String: Any]? = nil) async throws -> [String: Any] {
        var s = try await handshake()
        s.seq = s.seq &+ 1
        var seqBE = s.seq.bigEndian
        let seqBytes = Data(bytes: &seqBE, count: 4)
        let iv = s.ivBase + seqBytes

        var payload: [String: Any] = ["method": method]
        if let params { payload["params"] = params }
        let plain = try JSONSerialization.data(withJSONObject: payload)

        let cipher = try aes(plain, key: s.key, iv: iv, encrypt: true)
        let signature = sha256(s.sig + seqBytes + cipher)
        let (data, resp) = try await post("/app/request?seq=\(s.seq)", body: signature + cipher, cookie: s.cookie)
        guard resp.statusCode == 200 else { throw LocalError.http(resp.statusCode, "request") }
        guard data.count > 32 else { throw LocalError.json }

        let decrypted = try aes(data.suffix(from: data.startIndex + 32), key: s.key, iv: iv, encrypt: false)
        guard let obj = try JSONSerialization.jsonObject(with: decrypted) as? [String: Any] else { throw LocalError.json }
        if let code = obj["error_code"] as? Int, code != 0 { throw TapoError.api(code) }
        return obj
    }

    func deviceInfo() async throws -> [String: Any] {
        let r = try await request("get_device_info")
        return (r["result"] as? [String: Any]) ?? [:]
    }

    func setOn(_ on: Bool) async throws {
        _ = try await request("set_device_info", params: ["device_on": on])
    }
}

/// IP камери у домашній мережі (Tapo → камера → ⚙️ → Інформація про пристрій).
enum CameraAddress {
    static let key = "camera_ip"
    static var ip: String { SharedDefaults.defaults.string(forKey: key) ?? "" }
    static func set(_ value: String) {
        SharedDefaults.defaults.set(value.trimmingCharacters(in: .whitespaces), forKey: key)
    }
}

/// Проста перевірка "пристрій відповідає в мережі" (TCP-з'єднання з портом).
enum Reachability {
    static func isReachable(host: String, ports: [UInt16] = [443, 554, 2020], timeout: TimeInterval = 2.5) async -> Bool {
        for port in ports {
            if await check(host: host, port: port, timeout: timeout) { return true }
        }
        return false
    }

    private static func check(host: String, port: UInt16, timeout: TimeInterval) async -> Bool {
        guard let p = NWEndpoint.Port(rawValue: port) else { return false }
        return await withCheckedContinuation { cont in
            let conn = NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp)
            let lock = NSLock()
            var done = false
            func finish(_ ok: Bool) {
                lock.lock(); defer { lock.unlock() }
                if done { return }
                done = true
                conn.cancel()
                cont.resume(returning: ok)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting: finish(false)
                default: break
                }
            }
            conn.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }
}
