import Foundation

/// ChatGPT / Codex.
/// 1) En vivo: usa la sesión de Codex (~/.codex/auth.json) y consulta chatgpt.com/backend-api/wham/usage.
///    Nunca renueva ni modifica el token.
/// 2) Alternativa: el último `rate_limits` que Codex escribió en ~/.codex/sessions/**/*.jsonl.
enum CodexProvider {
    static var liveSource: String { L("En vivo (cuenta de ChatGPT)", "Live (ChatGPT account)") }
    static var localSource: String { L("Sesiones locales de Codex", "Local Codex sessions") }

    static func fetch() async -> ProviderStatus {
        let live = await fetchLive()
        if case .success(let st) = live { return st }
        var st = await Task.detached { fetchLocal() }.value
        if case .failure(let msg) = live, !st.windows.isEmpty {
            st.error = msg
        }
        return st
    }

    // MARK: En vivo

    enum LiveResult { case success(ProviderStatus), failure(String) }

    private static func fetchLive() async -> LiveResult {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/auth.json")
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = obj["tokens"] as? [String: Any],
              let access = tokens["access_token"] as? String else {
            return .failure(L("Sin sesión de Codex: ejecuta `codex login` para datos en vivo", "Not signed in to Codex: run `codex login` for live data"))
        }
        var req = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        if let acc = tokens["account_id"] as? String { req.setValue(acc, forHTTPHeaderField: "ChatGPT-Account-Id") }
        req.setValue("codex_cli_rs", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        do {
            let (body, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 || code == 403 { return .failure(L("Sesión de Codex caducada: abre Codex para renovarla", "Codex session expired: open Codex to renew it")) }
            guard code == 200, let o = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let rl = o["rate_limit"] as? [String: Any] else {
                return .failure(L("ChatGPT respondió HTTP \(code)", "ChatGPT returned HTTP \(code)"))
            }
            var st = ProviderStatus(provider: .codex)
            for key in ["primary_window", "secondary_window"] {
                guard let w = rl[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue else { continue }
                let secs = (w["limit_window_seconds"] as? NSNumber)?.intValue ?? 0
                let reset = (w["reset_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                st.windows.append(window(minutes: secs / 60, fallbackPrimary: key == "primary_window", used: used, reset: reset))
            }
            if (rl["limit_reached"] as? Bool) == true, let i = st.windows.firstIndex(where: { $0.kind == .session }),
               st.windows[i].rawUsed < 100, !st.windows.contains(where: { $0.rawUsed >= 100 }) {
                let w = st.windows[i]
                st.windows[i] = QuotaWindow(label: w.label, kind: w.kind, rawUsed: 100, resetsAt: w.resetsAt)
            }
            guard !st.windows.isEmpty else { return .failure(L("Respuesta de ChatGPT sin datos de cuota", "ChatGPT response had no quota data")) }
            st.plan = (o["plan_type"] as? String).map(planName)
            st.updatedAt = Date()
            st.source = liveSource
            return .success(st)
        } catch {
            return .failure(L("Sin conexión con ChatGPT", "Can't reach ChatGPT"))
        }
    }

    private static func planName(_ p: String) -> String {
        switch p.lowercased() {
        case "plus": return "Plus"
        case "pro": return "Pro"
        case "team": return "Team"
        case "business": return "Business"
        case "enterprise": return "Enterprise"
        case "edu": return "Edu"
        case "free": return L("Gratis", "Free")
        default: return p.capitalized
        }
    }

    private static func window(minutes: Int, fallbackPrimary: Bool, used: Double, reset: Date?) -> QuotaWindow {
        let kind: WindowKind
        let label: String
        switch minutes {
        case 300: kind = .session; label = L("Sesión de 5 h", "5-hour session")
        case 10080: kind = .weekly; label = L("Semanal", "Weekly")
        default:
            kind = fallbackPrimary ? .session : .weekly
            label = minutes > 0 ? (minutes >= 1440 ? L("\(minutes / 1440) días", "\(minutes / 1440) days") : "\(minutes / 60) h") : (fallbackPrimary ? L("Sesión", "Session") : L("Semanal", "Weekly"))
        }
        return QuotaWindow(label: label, kind: kind, rawUsed: used, resetsAt: reset)
    }

    // MARK: Archivos locales

    static func fetchLocal() -> ProviderStatus {
        var st = ProviderStatus(provider: .codex)
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            st.error = L("No se encontró ~/.codex/sessions", "~/.codex/sessions not found"); return st
        }
        var files: [(URL, Date)] = []
        for case let u as URL in en where u.pathExtension == "jsonl" {
            let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            files.append((u, d))
        }
        files.sort { $0.1 > $1.1 }
        for (url, mod) in files.prefix(8) {
            guard let rl = latestRateLimits(url) else { continue }
            for key in ["primary", "secondary"] {
                guard let w = rl[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue else { continue }
                let mins = (w["window_minutes"] as? NSNumber)?.intValue ?? 0
                let reset = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                st.windows.append(window(minutes: mins, fallbackPrimary: key == "primary", used: used, reset: reset))
            }
            if !st.windows.isEmpty { st.updatedAt = mod; st.source = localSource; return st }
        }
        st.error = L("Sin datos de cuota todavía (usa Codex una vez)", "No quota data yet (use Codex once)")
        return st
    }

    private static func latestRateLimits(_ url: URL) -> [String: Any]? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 1_000_000 ? size - 1_000_000 : 0)
        guard let data = try? h.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true).reversed() where line.contains("\"rate_limits\"") {
            guard let d = line.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d),
                  let rl = find(obj, key: "rate_limits") as? [String: Any], rl["primary"] != nil || rl["secondary"] != nil else { continue }
            return rl
        }
        return nil
    }

    private static func find(_ obj: Any, key: String) -> Any? {
        if let d = obj as? [String: Any] {
            if let v = d[key], !(v is NSNull) { return v }
            for v in d.values { if let r = find(v, key: key) { return r } }
        } else if let a = obj as? [Any] {
            for v in a { if let r = find(v, key: key) { return r } }
        }
        return nil
    }
}
