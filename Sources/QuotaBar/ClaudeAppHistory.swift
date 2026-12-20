import Foundation

/// Alternativa para Claude cuando la CLI no tiene sesión: el historial que guarda la app Claude.
enum ClaudeAppHistory {
    static var sourceName: String { L("Historial de la app Claude", "Claude app history") }

    static func read() -> ProviderStatus? {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude")
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("plan-usage-history.json")),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let samples = obj["samples"] as? [[String: Any]] else { return nil }
        var org: String? = nil
        if let cd = try? Data(contentsOf: dir.appendingPathComponent("config.json")),
           let c = try? JSONSerialization.jsonObject(with: cd) as? [String: Any] { org = c["lastActiveOrgUuid"] as? String }
        func useful(_ s: [String: Any]) -> Bool {
            guard let u = s["u"] as? [String: Any] else { return false }
            return (u["fh"] as? NSNumber) != nil || (u["sd"] as? NSNumber) != nil
        }
        var cands = samples.filter(useful)
        if let o = org, cands.contains(where: { ($0["org"] as? String) == o }) { cands = cands.filter { ($0["org"] as? String) == o } }
        guard let last = cands.max(by: { (($0["t"] as? NSNumber)?.doubleValue ?? 0) < (($1["t"] as? NSNumber)?.doubleValue ?? 0) }),
              let t = (last["t"] as? NSNumber)?.doubleValue, let u = last["u"] as? [String: Any] else { return nil }
        let sampleDate = Date(timeIntervalSince1970: t / 1000)
        var st = ProviderStatus(provider: .claude)
        for (key, label, kind, span) in [("fh", L("Sesión de 5 h", "5-hour session"), WindowKind.session, 5.0 * 3600), ("sd", L("Semanal", "Weekly"), WindowKind.weekly, 7.0 * 86400)] {
            guard let v = (u[key] as? NSNumber)?.doubleValue else { continue }
            st.windows.append(QuotaWindow(label: label, kind: kind, rawUsed: v, resetsAt: sampleDate.addingTimeInterval(span), resetIsUpperBound: true))
        }
        st.updatedAt = sampleDate
        st.source = sourceName
        return st
    }
}
