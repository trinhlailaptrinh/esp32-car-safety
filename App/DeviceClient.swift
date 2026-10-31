import Foundation

enum Sensor: String {
    case gas, radar
}

/// Gọi HTTP API của ESP32 (mặc định http://192.168.4.1).
struct DeviceClient: Sendable {
    var host: String

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 2.5
        cfg.waitsForConnectivity = false
        // WiFi của ESP32 không có Internet, không để iOS chuyển sang 4G
        cfg.allowsCellularAccess = false
        return URLSession(configuration: cfg)
    }()

    private func url(_ path: String, _ query: [String: String] = [:]) throws -> URL {
        var comps = URLComponents()
        comps.scheme = "http"
        let parts = host.trimmingCharacters(in: .whitespaces).split(separator: ":")
        comps.host = parts.first.map(String.init) ?? "192.168.4.1"
        if parts.count > 1, let port = Int(parts[1]) { comps.port = port }
        comps.path = path
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let u = comps.url else { throw URLError(.badURL) }
        return u
    }

    func status() async throws -> DeviceStatus {
        let (data, resp) = try await Self.session.data(from: url("/api/status"))
        try Self.check(resp)
        return try JSONDecoder().decode(DeviceStatus.self, from: data)
    }

    func setParked(_ on: Bool) async throws { try await post("/api/park", ["on": on ? "1" : "0"]) }
    func silence() async throws { try await post("/api/silence") }
    func calibrate() async throws { try await post("/api/calibrate") }
    func setSensor(_ s: Sensor, on: Bool) async throws {
        try await post("/api/sensor", ["name": s.rawValue, "on": on ? "1" : "0"])
    }

    private func post(_ path: String, _ query: [String: String] = [:]) async throws {
        var req = URLRequest(url: try url(path, query))
        req.httpMethod = "POST"
        let (_, resp) = try await Self.session.data(for: req)
        try Self.check(resp)
    }

    private static func check(_ resp: URLResponse) throws {
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }
}
