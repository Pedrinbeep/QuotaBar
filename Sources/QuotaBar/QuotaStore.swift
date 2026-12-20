import AppKit
import Foundation
import UserNotifications

struct BarSegment: Equatable {
    enum Level { case ok, warning, critical, unknown }
    let provider: ProviderID
    let text: String
    let level: Level
    let dimmed: Bool
}

@MainActor
final class QuotaStore: ObservableObject {
    @Published private(set) var statuses: [ProviderID: ProviderStatus] = [:]
    @Published private(set) var refreshing: Set<ProviderID> = []
    @Published private(set) var now = Date()

    @Published var visible: Set<ProviderID> { didSet { defaults.set(visible.map(\.rawValue), forKey: "visible") } }
    @Published var agPool: AGPool { didSet { defaults.set(agPool.rawValue, forKey: "agPool") } }
    @Published var notificationsOn: Bool { didSet { defaults.set(notificationsOn, forKey: "notifications") } }
    @Published var showCountdownWhenEmpty: Bool { didSet { defaults.set(showCountdownWhenEmpty, forKey: "countdown") } }

    private let defaults = UserDefaults.standard
    private var lastFetch: [ProviderID: Date] = [:]
    private var notified = Set<String>()
    private var wasExhausted = Set<String>()
    private var timer: Timer?
    private var started = false
    private let canNotify = Bundle.main.bundleIdentifier != nil

    init() {
        visible = Set((defaults.stringArray(forKey: "visible") ?? ProviderID.allCases.map(\.rawValue)).compactMap(ProviderID.init))
        agPool = AGPool(rawValue: defaults.string(forKey: "agPool") ?? "") ?? .gemini
        notificationsOn = defaults.object(forKey: "notifications") as? Bool ?? true
        showCountdownWhenEmpty = defaults.object(forKey: "countdown") as? Bool ?? true
        if let data = defaults.data(forKey: "cache.v2"),
           let cached = try? JSONDecoder().decode([ProviderStatus].self, from: data) {
            for var s in cached { s.stale = true; statuses[s.provider] = s }
        }
        notified = Set(defaults.stringArray(forKey: "notified") ?? [])
        for id in ProviderID.allCases where statuses[id] == nil { statuses[id] = ProviderStatus(provider: id) }
    }

    func status(_ id: ProviderID) -> ProviderStatus { statuses[id] ?? ProviderStatus(provider: id) }

    // MARK: Ciclo de refresco

    func start() {
        guard !started else { return }
        started = true
        if canNotify {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        refreshAll(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer?.tolerance = 5
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshAll(force: true) }
        }
    }

    private func interval(_ id: ProviderID) -> TimeInterval {
        switch id {
        case .codex: return status(.codex).source == CodexProvider.liveSource ? 90 : 30
        case .antigravity: return 60
        case .claude: return status(.claude).source == ClaudeProvider.liveSource ? 120 : 60
        }
    }

    private func tick() {
        now = Date()
        for id in ProviderID.allCases {
            if Date().timeIntervalSince(lastFetch[id] ?? .distantPast) >= interval(id) - 2 {
                Task { await refresh(id) }
            }
        }
        evaluateAlerts()
    }

    /// `force: false` respeta un mínimo de 20 s entre consultas (p. ej. al abrir el menú).
    func refreshAll(force: Bool = false) {
        now = Date()
        for id in ProviderID.allCases {
            if force || Date().timeIntervalSince(lastFetch[id] ?? .distantPast) > 20 {
                Task { await refresh(id) }
            }
        }
    }

    func refresh(_ id: ProviderID) async {
        guard !refreshing.contains(id) else { return }
        refreshing.insert(id)
        lastFetch[id] = Date()
        let prev = statuses[id]
        var new: ProviderStatus
        switch id {
        case .codex: new = await CodexProvider.fetch()
        case .claude: new = await ClaudeProvider.fetch(previous: prev)
        case .antigravity: new = await AntigravityProvider.fetch()
        }
        // Si la fuente no respondió, se conserva el último dato (las ventanas cuyo reinicio ya pasó se muestran como reiniciadas).
        if new.windows.isEmpty, var p = prev, !p.windows.isEmpty {
            p.error = new.error
            p.stale = true
            new = p
        }
        statuses[id] = new
        refreshing.remove(id)
        now = Date()
        save()
        evaluateAlerts()
    }

    private func save() {
        let list = ProviderID.allCases.compactMap { statuses[$0] }.filter { !$0.windows.isEmpty }
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: "cache.v2") }
    }

    // MARK: Lo que se muestra en la barra

    /// La ventana que representa "la cuota de 5 h" de cada proveedor.
    func barWindow(_ id: ProviderID) -> QuotaWindow? {
        let st = status(id)
        // Si el límite semanal está agotado, manda ese (la de 5 h no sirve de nada).
        if id != .antigravity, let wk = st.windows.first(where: { $0.kind != .session && $0.exhausted(at: now) }) { return wk }
        let sessions = st.sessionWindows
        guard !sessions.isEmpty else { return st.windows.first }
        if id == .antigravity {
            switch agPool {
            case .gemini: return sessions.first { $0.group == "gemini" } ?? sessions.first
            case .claude: return sessions.first { $0.group == "claude" } ?? sessions.first
            case .lowest: return sessions.min { $0.remaining(at: now) < $1.remaining(at: now) }
            }
        }
        return sessions.first
    }

    var barSegments: [BarSegment] {
        ProviderID.allCases.filter { visible.contains($0) }.map { id in
            let st = status(id)
            guard let w = barWindow(id) else {
                return BarSegment(provider: id, text: "–", level: .unknown, dimmed: true)
            }
            let rem = w.remaining(at: now)
            let level = Self.level(remaining: rem)
            let text: String
            if showCountdownWhenEmpty, w.exhausted(at: now), let r = w.resetsAt {
                text = Fmt.countdown(to: r, from: now, compact: true)
            } else {
                text = "\(Int(rem.rounded()))%"
            }
            let dimmed = st.stale && st.updatedAt.map { now.timeIntervalSince($0) > 15 * 60 } ?? true
            return BarSegment(provider: id, text: text, level: level, dimmed: dimmed && !w.isReset(at: now))
        }
    }

    nonisolated static func level(remaining: Double) -> BarSegment.Level {
        if remaining <= 10 { return .critical }
        if remaining <= 25 { return .warning }
        return .ok
    }

    // MARK: Avisos

    private func evaluateAlerts() {
        guard canNotify, notificationsOn else { return }
        for id in ProviderID.allCases {
            let st = status(id)
            for w in st.windows where w.kind != .other {
                let key = "\(id.rawValue)|\(w.label)"
                let rem = w.remaining(at: now)
                let stamp = Int(w.resetsAt?.timeIntervalSince1970 ?? 0)
                if w.exhausted(at: now) {
                    wasExhausted.insert(key)
                    notify(key: "\(key)|x|\(stamp)", title: L("\(id.name): cuota agotada", "\(id.name): quota exhausted"),
                           body: L("\(w.label): sin cuota.", "\(w.label): no quota left.") + (w.resetsAt.map { L(" Vuelve a las \(Fmt.clock($0, from: now)) (en \(Fmt.countdown(to: $0, from: now))).", " Back at \(Fmt.clock($0, from: now)) (in \(Fmt.countdown(to: $0, from: now))).") } ?? ""))
                } else if rem <= 10 {
                    notify(key: "\(key)|w|\(stamp)", title: L("\(id.name): queda poca cuota", "\(id.name): quota running low"),
                           body: L("\(w.label): queda un \(Int(rem.rounded())) %.", "\(w.label): \(Int(rem.rounded()))% left.") + (w.resetsAt.map { L(" Se reinicia a las \(Fmt.clock($0, from: now)).", " Resets at \(Fmt.clock($0, from: now)).") } ?? ""))
                } else if wasExhausted.contains(key), rem >= 50 {
                    wasExhausted.remove(key)
                    notify(key: "\(key)|r|\(stamp)", title: L("\(id.name): cuota disponible", "\(id.name): quota available"), body: L("\(w.label): vuelves a tener cuota.", "\(w.label): you have quota again."))
                }
            }
        }
    }

    private func notify(key: String, title: String, body: String) {
        guard notified.insert(key).inserted else { return }
        defaults.set(Array(notified.suffix(200)), forKey: "notified")
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: c, trigger: nil))
    }
}
