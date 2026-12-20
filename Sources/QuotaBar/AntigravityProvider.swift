import Foundation

/// Antigravity: pregunta al servidor de lenguaje local que arranca la propia app.
/// Antigravity publica su puerto y su token CSRF en ~/.gemini/antigravity/daemon/*.json;
/// GetUserStatus devuelve, por modelo, la fracción de cuota restante y la hora de reinicio.
/// Los modelos comparten cuota por familia (Gemini, Claude…), así que se agrupan.
enum AntigravityProvider {
    static var liveSource: String { L("En vivo (Antigravity abierto)", "Live (Antigravity open)") }

    private struct Daemon: Decodable {
        let pid: Int32
        let httpsPort: Int?
        let httpPort: Int?
        let csrfToken: String
    }

    static func fetch() async -> ProviderStatus {
        var st = ProviderStatus(provider: .antigravity)
        let daemons = runningDaemons()
        if daemons.isEmpty {
            st.error = L("Antigravity está cerrado: se muestra el último dato conocido", "Antigravity is closed: showing the last known data")
            return st
        }
        for d in daemons {
            for url in endpoints(d) {
                guard let obj = await post(url, token: d.csrfToken) else { continue }
                if parse(obj, into: &st) {
                    st.updatedAt = Date()
                    st.source = liveSource
                    return st
                }
            }
        }
        st.error = L("Antigravity no devolvió la cuota (¿sesión iniciada?)", "Antigravity returned no quota (are you signed in?)")
        return st
    }

    private static func runningDaemons() -> [Daemon] {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity/daemon")
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        let sorted = files.filter { $0.pathExtension == "json" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        return sorted.compactMap { url -> Daemon? in
            guard let data = try? Data(contentsOf: url), let d = try? JSONDecoder().decode(Daemon.self, from: data) else { return nil }
            return (kill(d.pid, 0) == 0 || errno == EPERM) ? d : nil
        }
    }

    private static func endpoints(_ d: Daemon) -> [URL] {
        let path = "/exa.language_server_pb.LanguageServerService/GetUserStatus"
        var out: [URL] = []
        if let p = d.httpPort, p > 0 { out.append(URL(string: "http://127.0.0.1:\(p)\(path)")!) }
        if let p = d.httpsPort, p > 0 { out.append(URL(string: "https://127.0.0.1:\(p)\(path)")!) }
        return out
    }

    /// Sesión que acepta el certificado autofirmado solo de 127.0.0.1.
    private final class LocalTrust: NSObject, URLSessionDelegate {
        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            if challenge.protectionSpace.host == "127.0.0.1", let trust = challenge.protectionSpace.serverTrust {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
        }
    }
    private static let session = URLSession(configuration: .ephemeral, delegate: LocalTrust(), delegateQueue: nil)

    private static func post(_ url: URL, token: String) async -> [String: Any]? {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        req.setValue(token, forHTTPHeaderField: "X-Codeium-Csrf-Token")
        req.httpBody = #"{"metadata":{"ideName":"antigravity","extensionName":"antigravity","locale":"es"}}"#.data(using: .utf8)
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    private static func parse(_ obj: [String: Any], into st: inout ProviderStatus) -> Bool {
        guard let us = obj["userStatus"] as? [String: Any],
              let cfg = us["cascadeModelConfigData"] as? [String: Any],
              let models = cfg["clientModelConfigs"] as? [[String: Any]] else { return false }

        struct Pool { var remaining: Double; var reset: Date?; var count: Int }
        var pools: [String: Pool] = [:]
        for m in models {
            guard let q = m["quotaInfo"] as? [String: Any] else { continue }
            // Cuando un modelo está agotado, Antigravity omite remainingFraction.
            let rem = (q["remainingFraction"] as? NSNumber)?.doubleValue ?? 0
            let reset = (q["resetTime"] as? String).flatMap(Fmt.parseISO)
            let fam = family(of: (m["label"] as? String) ?? (m["modelId"] as? String) ?? "")
            if var p = pools[fam] {
                p.count += 1
                if rem < p.remaining { p.remaining = rem; p.reset = reset }
                pools[fam] = p
            } else {
                pools[fam] = Pool(remaining: rem, reset: reset, count: 1)
            }
        }
        guard !pools.isEmpty else { return false }

        let order = ["gemini", "claude", "gpt"]
        let names = ["gemini": L("Modelos Gemini", "Gemini models"), "claude": L("Modelos Claude", "Claude models"), "gpt": L("Modelos GPT", "GPT models")]
        for fam in pools.keys.sorted(by: { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }) {
            let p = pools[fam]!
            st.windows.append(QuotaWindow(label: names[fam] ?? fam.capitalized, kind: .session,
                                          rawUsed: (1 - min(max(p.remaining, 0), 1)) * 100,
                                          resetsAt: p.reset, group: fam))
        }
        let tier = (us["userTier"] as? [String: Any])?["name"] as? String
        let plan = ((us["planStatus"] as? [String: Any])?["planInfo"] as? [String: Any])?["planName"] as? String
        st.plan = tier ?? plan
        return true
    }

    private static func family(of label: String) -> String {
        let l = label.lowercased()
        if l.contains("claude") { return "claude" }
        if l.contains("gpt") { return "gpt" }
        return "gemini"
    }
}
