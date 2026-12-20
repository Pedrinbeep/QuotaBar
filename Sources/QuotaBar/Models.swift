import Foundation

/// Idioma de la interfaz: español si el Mac está en español; si no, inglés.
let isSpanish: Bool = (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es")
@inline(__always) func L(_ es: String, _ en: String) -> String { isSpanish ? es : en }

enum ProviderID: String, CaseIterable, Codable, Identifiable {
    case codex, claude, antigravity
    var id: String { rawValue }

    var name: String {
        switch self {
        case .codex: return "ChatGPT · Codex"
        case .claude: return "Claude Code"
        case .antigravity: return "Antigravity"
        }
    }

    /// App instalada de la que se toma el icono.
    var appPaths: [String] {
        switch self {
        case .codex: return ["/Applications/ChatGPT.app", "/Applications/Codex.app"]
        case .claude: return ["/Applications/Claude.app"]
        case .antigravity: return ["/Applications/Antigravity.app"]
        }
    }

    var fallbackSymbol: String {
        switch self {
        case .codex: return "bubble.left.and.bubble.right.fill"
        case .claude: return "asterisk"
        case .antigravity: return "arrow.up.circle.fill"
        }
    }
}

enum WindowKind: String, Codable { case session, weekly, other }

struct QuotaWindow: Identifiable, Codable, Equatable {
    var id: String { label }
    let label: String
    let kind: WindowKind
    /// Porcentaje usado (0–100) tal como lo dio la fuente.
    let rawUsed: Double
    let resetsAt: Date?
    var resetIsUpperBound: Bool = false
    /// Para Antigravity: "gemini", "claude", "gpt".
    var group: String? = nil

    /// Si la hora de reinicio ya pasó, la ventana se considera reiniciada aunque el dato sea viejo.
    func isReset(at now: Date = Date()) -> Bool { resetsAt.map { $0 <= now } ?? false }
    func used(at now: Date = Date()) -> Double { isReset(at: now) ? 0 : min(max(rawUsed, 0), 100) }
    func remaining(at now: Date = Date()) -> Double { 100 - used(at: now) }
    func exhausted(at now: Date = Date()) -> Bool { used(at: now) >= 99.5 }
}

struct ProviderStatus: Codable, Equatable {
    let provider: ProviderID
    var windows: [QuotaWindow] = []
    var error: String? = nil
    var updatedAt: Date? = nil
    var source: String? = nil
    var plan: String? = nil
    /// Los datos son de una lectura anterior (la fuente no respondió esta vez).
    var stale: Bool = false

    var sessionWindows: [QuotaWindow] { windows.filter { $0.kind == .session } }
}

enum AGPool: String, CaseIterable, Codable, Identifiable {
    case gemini, claude, lowest
    var id: String { rawValue }
    var title: String {
        switch self {
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        case .lowest: return L("El más bajo", "Lowest")
        }
    }
}

enum Fmt {
    static func countdown(to date: Date, from now: Date = Date(), compact: Bool = false) -> String {
        let secs = max(0, Int(date.timeIntervalSince(now)))
        let d = secs / 86400, h = (secs % 86400) / 3600, m = (secs % 3600) / 60
        if compact {
            if d > 0 { return "\(d)d\(h)h" }
            if h > 0 { return "\(h)h\(String(format: "%02d", m))" }
            return "\(max(m, 1))m"
        }
        if d > 0 { return "\(d) d \(h) h" }
        if h > 0 { return "\(h) h \(m) min" }
        return "\(max(m, 1)) min"
    }

    static func clock(_ date: Date, from now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Locale.preferredLanguages.first ?? "en")
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { f.setLocalizedDateFormatFromTemplate("HHmm") }
        else if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: t) { f.dateFormat = isSpanish ? "'mañana' HH:mm" : "'tomorrow' HH:mm" }
        else { f.setLocalizedDateFormatFromTemplate("EEEdHHmm") }
        return f.string(from: date)
    }

    static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}
