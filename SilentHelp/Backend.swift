import Foundation
import Security

enum DeviceToken {
    private static var query: [String: Any] {
        var result: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "SilentHelp pairing",
            kSecAttrAccount as String: "device"
        ]
        #if !targetEnvironment(simulator)
        if let group = Bundle.main.object(forInfoDictionaryKey: "SilentHelpAppGroup") as? String {
            result[kSecAttrAccessGroup as String] = group
        }
        #endif
        return result
    }

    static var stored: (server: String, token: String)? {
        var search = query
        search[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let values = try? JSONDecoder().decode([String].self, from: data), values.count == 2
        else { return nil }
        return (values[0], values[1])
    }

    static func save(_ token: String, server: String) -> Bool {
        guard let data = try? JSONEncoder().encode([server, token]) else { return false }
        let attrs = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func disconnect() {
        SecItemDelete(query as CFDictionary)
    }
}

struct Backend {
    static let defaultServer = "https://silenthelp.org"
    let server: String

    struct MonitorReply: Decodable {
        struct Judgment: Decodable {
            let riskLevel: Severity
            let surface: Surface
        }
        let judgment: Judgment
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 8
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func normalizedServer(_ input: String) -> String? {
        guard var url = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else { return nil }
        url.scheme = "https"
        url.host = host.lowercased()
        url.path = ""
        return url.url?.absoluteString
    }

    func classify(_ text: String) async throws -> MonitorReply.Judgment {
        let isHosted = server == Self.defaultServer
        let data = try await request(isHosted ? "/api/monitor" : "/classify",
                                     body: [isHosted ? "text" : "message": text])
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(MonitorReply.self, from: data).judgment
    }

    func verifyPairing(_ token: String) async throws {
        _ = try await request("/api/agent_prefs", token: token)
    }

    func logRhythm(_ kind: String) async throws {
        guard let entry = DeviceToken.stored, entry.server == server else {
            throw URLError(.userAuthenticationRequired)
        }
        _ = try await request("/api/behavioral/log", body: ["kind": kind], token: entry.token)
    }

    private func request(_ path: String, body: [String: String]? = nil, token: String? = nil) async throws -> Data {
        guard let server = Self.normalizedServer(server), let url = URL(string: server + path) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 7)
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        if let token { request.setValue(token, forHTTPHeaderField: "X-Device-Token") }
        let (data, response) = try await Self.session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200...299).contains(status) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
