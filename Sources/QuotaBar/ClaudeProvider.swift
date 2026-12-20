import Foundation

/// Claude Code.
/// 1) En vivo: token de "Claude Code-credentials" del Llavero → api.anthropic.com/api/oauth/usage.
///    Nunca renueva ni guarda el token.
/// 2) Alternativa: historial local de la app Claude (sin hora exacta de reinicio).
enum ClaudeProvider {
    static let liveSource = "En vivo (cuenta de Claude)"

    static func fetch(previous: ProviderStatus?) async -> ProviderStatus {
        func fail(_ msg: String, transient: Bool) -> ProviderStatus {
            // Un fallo pasajero no debe sustituir un dato en vivo reciente por el historial (menos preciso).
            if transient, var p = previous, p.source == liveSource, !p.windows.isEmpty,
               let u = p.updatedAt, Date().timeIntervalSince(u) < 30 * 60 {
                p.error = msg; p.stale = true
                return p
            }
            if var h = ClaudeAppHistory.read() {
                h.error = transient ? msg : "Para datos en vivo: ejecuta `claude` en Terminal (inicia sesión con /login si hace falta)"
                return h
            }
            var s = previous ?? ProviderStatus(provider: .claude)
            s.error = msg; s.stale = !s.windows.isEmpty
            return s
        }

        let token: (access: String, expiresAt: Date?)
        switch readToken() {
        case .unreadable: return fail("No se pudo leer el Llavero (¿permiso denegado?)", transient: false)
        case .noLogin: return fail("Claude Code no tiene sesión iniciada", transient: false)
        case .token(let a, let e): token = (a, e)
        }
        if let exp = token.expiresAt, exp < Date() {
            return fail("La sesión de Claude Code caducó: abre `claude` para renovarla", transient: false)
        }

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.setValue("Bearer \(token.access)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 20
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 { return fail("Token de Claude no válido: abre `claude` para renovarlo", transient: false) }
            if code == 429 { return fail("Demasiadas consultas; reintento en unos minutos", transient: true) }
            guard code == 200, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return fail("Respuesta inesperada de Claude (HTTP \(code))", transient: true)
            }
            var st = ProviderStatus(provider: .claude)
            let keys: [(String, String, WindowKind)] = [
                ("five_hour", "Sesión de 5 h", .session),
                ("seven_day", "Semanal (todos los modelos)", .weekly),
                ("seven_day_opus", "Semanal Opus", .other),
                ("seven_day_sonnet", "Semanal Sonnet", .other),
            ]
            for (key, label, kind) in keys {
                guard let w = obj[key] as? [String: Any], let u = (w["utilization"] as? NSNumber)?.doubleValue else { continue }
                let reset = (w["resets_at"] as? String).flatMap(Fmt.parseISO)
                st.windows.append(QuotaWindow(label: label, kind: kind, rawUsed: u, resetsAt: reset))
            }
            if st.windows.isEmpty { return fail("Respuesta de Claude sin datos de cuota", transient: true) }
            st.updatedAt = Date()
            st.source = liveSource
            st.plan = cachedPlan
            return st
        } catch {
            return fail("Sin conexión con Claude", transient: true)
        }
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
