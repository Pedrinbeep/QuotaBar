import Foundation

/// Claude Code.
/// 1) En vivo: token de "Claude Code-credentials" del Llavero → api.anthropic.com/api/oauth/usage.
///    Si la sesión caducó, ClaudeRenewer hace que Claude Code la renueve en segundo plano.
/// 2) Alternativa: historial local de la app Claude (sin hora exacta de reinicio).
enum ClaudeProvider {
    static var liveSource: String { L("En vivo (cuenta de Claude)", "Live (Claude account)") }

    static func fetch(previous: ProviderStatus?) async -> ProviderStatus {
        func fail(_ msg: String, transient: Bool) -> ProviderStatus {
            // Un fallo pasajero no debe sustituir un dato en vivo reciente por el historial (menos preciso).
            if transient, var p = previous, p.source == liveSource, !p.windows.isEmpty,
               let u = p.updatedAt, Date().timeIntervalSince(u) < 30 * 60 {
                p.error = msg; p.stale = true
                return p
            }
            if var h = ClaudeAppHistory.read() {
                h.error = msg
                return h
            }
            var s = previous ?? ProviderStatus(provider: .claude)
            s.error = msg; s.stale = !s.windows.isEmpty
            return s
        }

        var result = readToken()
        var renewal: ClaudeRenewer.Outcome? = nil
        if case .token(_, let exp?) = result, exp < Date().addingTimeInterval(30) {
            (result, renewal) = await renewed()
        }
        let access: String
        switch result {
        case .unreadable: return fail(L("No se pudo leer el Llavero (¿permiso denegado?)", "Could not read the Keychain (permission denied?)"), transient: false)
        case .noLogin: return fail(signInMessage, transient: false)
        case .token(let a, let exp):
            if let exp, exp < Date() { return fail(renewalMessage(renewal), transient: renewal != .notInstalled) }
            access = a
        }

        var (st, code) = await request(access)
        // Token rechazado aunque no figure como caducado: se intenta renovar una vez.
        if code == 401, renewal == nil {
            (result, renewal) = await renewed(rejected: access)
            if case .token(let a, _) = result, a != access { (st, code) = await request(a) }
        }
        if let st { return st }
        switch code {
        case nil: return fail(L("Sin conexión con Claude", "Can't reach Claude"), transient: true)
        case 401: return fail(renewalMessage(renewal), transient: renewal != .notInstalled)
        case 429: return fail(L("Demasiadas consultas; reintento en unos minutos", "Too many requests; retrying in a few minutes"), transient: true)
        case 200: return fail(L("Respuesta de Claude sin datos de cuota", "Claude response had no quota data"), transient: true)
        case let c?: return fail(L("Respuesta inesperada de Claude (HTTP \(c))", "Unexpected response from Claude (HTTP \(c))"), transient: true)
        }
    }

    private static var signInMessage: String {
        L("Inicia sesión una vez en Claude Code; después se renueva sola", "Sign in to Claude Code once; it renews itself after that")
    }

    private static func renewalMessage(_ o: ClaudeRenewer.Outcome?) -> String {
        if o == .notInstalled {
            return L("Sesión caducada y no encuentro Claude Code para renovarla", "Session expired and Claude Code was not found to renew it")
        }
        return L("No se pudo renovar la sesión de Claude; reintento automático. Si continúa, vuelve a iniciar sesión en Claude Code",
                 "Couldn't renew the Claude session; retrying automatically. If it persists, sign in to Claude Code again")
    }

    /// Hace que Claude Code renueve la sesión y vuelve a leer el token.
    private static func renewed(rejected: String? = nil) async -> (TokenResult, ClaudeRenewer.Outcome) {
        let outcome = await ClaudeRenewer.shared.renew()
        let result = readToken()
        if outcome == .ran || outcome == .failed {
            var ok = false
            if case .token(let a, let exp) = result { ok = a != rejected && (exp ?? .distantFuture) > Date() }
            await ClaudeRenewer.shared.report(ok: ok)
        }
        return (result, outcome)
    }

    /// Devuelve el estado si hay datos y el código HTTP (nil si no hubo conexión).
    private static func request(_ access: String) async -> (ProviderStatus?, Int?) {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 20
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return (nil, nil) }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return (nil, code) }
        var st = ProviderStatus(provider: .claude)
        let keys: [(String, String, WindowKind)] = [
            ("five_hour", L("Sesión de 5 h", "5-hour session"), .session),
            ("seven_day", L("Semanal (todos los modelos)", "Weekly (all models)"), .weekly),
            ("seven_day_opus", L("Semanal Opus", "Weekly Opus"), .other),
            ("seven_day_sonnet", L("Semanal Sonnet", "Weekly Sonnet"), .other),
        ]
        for (key, label, kind) in keys {
            guard let w = obj[key] as? [String: Any], let u = (w["utilization"] as? NSNumber)?.doubleValue else { continue }
            let reset = (w["resets_at"] as? String).flatMap(Fmt.parseISO)
            st.windows.append(QuotaWindow(label: label, kind: kind, rawUsed: u, resetsAt: reset))
        }
        if st.windows.isEmpty { return (nil, code) }
        st.updatedAt = Date()
        st.source = liveSource
        st.plan = cachedPlan
        return (st, code)
    }

    private enum TokenResult { case unreadable, noLogin, token(String, Date?) }

    private static var cachedPlan: String?

    private static func readToken() -> TokenResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let out = Pipe()
        p.standardOutput = out; p.standardError = Pipe()
        do { try p.run() } catch { return .unreadable }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus == 44 { return .noLogin }   // errSecItemNotFound
        guard p.terminationStatus == 0 else { return .unreadable }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = obj["claudeAiOauth"] as? [String: Any],
              let access = oauth["accessToken"] as? String else { return .noLogin }
        if let sub = oauth["subscriptionType"] as? String {
            cachedPlan = sub.prefix(1).uppercased() + sub.dropFirst()
        }
        let exp = (oauth["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return .token(access, exp)
    }
}
