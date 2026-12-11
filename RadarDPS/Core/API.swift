import Foundation
import UIKit

struct APIError: LocalizedError {
    let code: String
    let message: String
    let status: Int
    let raw: [String: Any]

    var errorDescription: String? { message }
    var link: String? { raw["link"] as? String }
    var id: Int? { raw["id"] as? Int }
}

enum Server {
    static let key = "radar.server"

    static var address: String {
        get {
            if let s = UserDefaults.standard.string(forKey: key), !s.isEmpty { return s }
            let d = (Bundle.main.object(forInfoDictionaryKey: "RadarServer") as? String ?? "").trimmingCharacters(in: .whitespaces)
            if d.isEmpty { return "" }
            return d.lowercased().hasPrefix("http") ? d : "https://" + d
        }
        set {
            var s = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty && !s.lowercased().hasPrefix("http") { s = "https://" + s }
            while s.hasSuffix("/") { s.removeLast() }
            UserDefaults.standard.set(s, forKey: key)
        }
    }

    static var base: URL? { URL(string: address) }
    static var isSet: Bool { Demo.on || base != nil && !address.isEmpty }
}

@MainActor
final class API {
    static let shared = API()

    var onAuthLost: (() -> Void)?
    var onJoinNeeded: ((String?) -> Void)?

    var token: String? {
        get { UserDefaults.standard.string(forKey: "radar.token") }
        set { UserDefaults.standard.set(newValue, forKey: "radar.token") }
    }

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 25
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = URLCache(memoryCapacity: 20_000_000, diskCapacity: 150_000_000)
        return URLSession(configuration: c)
    }()

    static let decoder = JSONDecoder()

    func url(_ path: String, _ query: [String: String?] = [:]) -> URL? {
        guard let base = Server.base ?? (Demo.on ? URL(string: "https://demo.radar") : nil) else { return nil }
        var c = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        let items = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }
        if !items.isEmpty { c?.queryItems = items.sorted { $0.name < $1.name } }
        return c?.url
    }

    func fileURL(_ id: Int) -> URL? { url("/api/chat/file/\(id)", ["t": token]) }
    func avatarURL(_ id: Int) -> URL? { url("/api/avatar/\(id)", ["t": token]) }
    func stickerName(_ id: String) -> String { "stk" + id }

    func get<T: Decodable>(_ path: String, _ query: [String: String?] = [:]) async throws -> T {
        try await send(path, method: "GET", query: query, body: nil)
    }

    func post<T: Decodable>(_ path: String, _ body: [String: Any] = [:]) async throws -> T {
        try await send(path, method: "POST", query: [:], body: body)
    }

    func patch<T: Decodable>(_ path: String, _ body: [String: Any]) async throws -> T {
        try await send(path, method: "PATCH", query: [:], body: body)
    }

    func delete<T: Decodable>(_ path: String) async throws -> T {
        try await send(path, method: "DELETE", query: [:], body: nil)
    }

    func send<T: Decodable>(_ path: String, method: String, query: [String: String?], body: [String: Any]?) async throws -> T {
        let data = try await raw(path, method: method, query: query, body: body)
        do { return try API.decoder.decode(T.self, from: data) }
        catch {
            #if DEBUG
            print("decode", path, error)
            #endif
            throw APIError(code: "decode", message: "Не удалось прочитать ответ сервера", status: 0, raw: [:])
        }
    }

    func raw(_ path: String, method: String = "GET", query: [String: String?] = [:], body: [String: Any]? = nil) async throws -> Data {
        if Demo.on { return try Demo.respond(method: method, path: path, query: query, body: body) }
        guard let u = url(path, query) else { throw APIError(code: "server", message: "Укажите адрес сервера в настройках", status: 0, raw: [:]) }
        var r = URLRequest(url: u)
        r.httpMethod = method
        if let token { r.setValue("Bearer " + token, forHTTPHeaderField: "authorization") }
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "content-type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return try await perform(r)
    }

    func upload<T: Decodable>(_ path: String, fields: [String: String], file: Data, field: String, filename: String, mime: String) async throws -> T {
        if Demo.on {
            let d = try Demo.respond(method: "POST", path: path, query: [:], body: fields)
            return try API.decoder.decode(T.self, from: d)
        }
        guard let u = url(path) else { throw APIError(code: "server", message: "Нет адреса сервера", status: 0, raw: [:]) }
        let boundary = "rdps" + UUID().uuidString
        var body = Data()
        func add(_ s: String) { body.append(s.data(using: .utf8)!) }
        for (k, v) in fields {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n")
        }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"\(filename)\"\r\nContent-Type: \(mime)\r\n\r\n")
        body.append(file)
        add("\r\n--\(boundary)--\r\n")
        var r = URLRequest(url: u)
        r.httpMethod = "POST"
        if let token { r.setValue("Bearer " + token, forHTTPHeaderField: "authorization") }
        r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "content-type")
        r.httpBody = body
        let data = try await perform(r)
        do { return try API.decoder.decode(T.self, from: data) }
        catch { throw APIError(code: "decode", message: "Не удалось прочитать ответ сервера", status: 0, raw: [:]) }
    }

    func download(_ url: URL) async throws -> Data {
        if Demo.on { return Demo.file(url) }
        let (d, resp) = try await session.data(from: url)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 { throw APIError(code: "file", message: "Файл недоступен", status: h.statusCode, raw: [:]) }
        return d
    }

    private func perform(_ r: URLRequest) async throws -> Data {
        let data: Data
        let resp: URLResponse
        do { (data, resp) = try await session.data(for: r) }
        catch {
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw APIError(code: "net", message: "Нет связи с сервером", status: 0, raw: [:])
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status >= 400 {
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            let code = obj["error"] as? String ?? "http"
            let msg = obj["message"] as? String ?? Self.defaultMessage(code, status)
            if status == 401 && (code == "auth" || code == "register") { onAuthLost?() }
            if status == 403 && code == "join" { onJoinNeeded?(obj["link"] as? String) }
            throw APIError(code: code, message: msg, status: status, raw: obj)
        }
        return data
    }

    static func defaultMessage(_ code: String, _ status: Int) -> String {
        switch code {
        case "auth": return "Нужно войти заново"
        case "register": return "Сначала зарегистрируйтесь в боте"
        case "banned": return "Доступ ограничен администратором"
        case "rate": return "Слишком часто. Подождите немного."
        case "forbidden": return "Нет доступа"
        case "not_found": return "Не найдено"
        default: return "Ошибка сервера (\(status))"
        }
    }
}

struct OK: Decodable { let ok: Bool? }
