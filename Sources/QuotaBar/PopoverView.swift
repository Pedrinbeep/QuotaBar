import ServiceManagement
import SwiftUI

private func levelColor(_ remaining: Double) -> Color {
    switch QuotaStore.level(remaining: remaining) {
    case .ok: return .green
    case .warning: return .orange
    case .critical: return .red
    case .unknown: return .secondary
    }
}

struct PopoverView: View {
    @ObservedObject var store: QuotaStore
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 10) {
            header
            ForEach(ProviderID.allCases) { id in
                ProviderCard(store: store, id: id)
            }
            if showSettings { SettingsPanel(store: store) }
            footer
        }
        .padding(12)
        .frame(width: 360)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "hourglass.bottomhalf.filled")
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 0) {
                Text("QuotaBar").font(.headline)
                Text(L("Cuota restante de tus IAs", "Remaining quota of your AIs")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                store.refreshAll(force: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(store.refreshing.isEmpty ? 0 : 360))
                    .animation(store.refreshing.isEmpty ? .default : .linear(duration: 0.8).repeatForever(autoreverses: false),
                               value: store.refreshing.isEmpty)
            }
            .buttonStyle(.borderless)
            .help(L("Refrescar ahora", "Refresh now"))
            .keyboardShortcut("r")
        }
    }

    private var footer: some View {
        HStack {
            Button {
                withAnimation(.snappy) { showSettings.toggle() }
            } label: {
                Label(L("Ajustes", "Settings"), systemImage: showSettings ? "chevron.up" : "gearshape")
            }
            Spacer()
            Button(L("Salir", "Quit")) { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.top, 2)
    }
}

struct ProviderCard: View {
    @ObservedObject var store: QuotaStore
    let id: ProviderID

    var body: some View {
        let st = store.status(id)
        let now = store.now
        let main = store.barWindow(id)
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(nsImage: Icons.icon(id))
                    .resizable()
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(id.name).font(.system(.body, weight: .semibold))
                        if let plan = st.plan {
                            Text(plan)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    subtitle(st, now: now)
                }
                Spacer(minLength: 4)
                if let w = main {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(Int(w.remaining(at: now).rounded()))%")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(levelColor(w.remaining(at: now)))
                        Text(w.kind == .session ? L("queda (5 h)", "left (5 h)") : L("queda (\(w.label.lowercased()))", "left (\(w.label.lowercased()))"))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                } else if store.refreshing.contains(id) {
                    ProgressView().controlSize(.small)
                }
            }

            ForEach(st.windows) { w in
                WindowRow(window: w, now: now, highlighted: w == main && st.windows.count > 1)
            }

            if let e = st.error {
                Label(e, systemImage: st.windows.isEmpty ? "exclamationmark.triangle.fill" : "info.circle")
                    .font(.caption)
                    .foregroundStyle(st.windows.isEmpty ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.background.secondary))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
    }

    @ViewBuilder private func subtitle(_ st: ProviderStatus, now: Date) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(st.source == nil ? Color.gray : (st.stale ? Color.orange : Color.green))
                .frame(width: 6, height: 6)
            if let u = st.updatedAt {
                Text("\(shortSource(st)) · \(relative(u, now: now))")
            } else {
                Text(store.refreshing.contains(id) ? L("Consultando…", "Checking…") : L("Sin datos", "No data"))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func shortSource(_ st: ProviderStatus) -> String {
        switch st.source {
        case CodexProvider.liveSource, ClaudeProvider.liveSource, AntigravityProvider.liveSource: return st.stale ? L("último dato", "last data") : L("en vivo", "live")
        case CodexProvider.localSource: return L("sesiones locales", "local sessions")
        case ClaudeAppHistory.sourceName: return L("historial de la app", "app history")
        default: return L("último dato", "last data")
        }
    }

    private func relative(_ d: Date, now: Date) -> String {
        let s = Int(now.timeIntervalSince(d))
        if s < 60 { return L("ahora mismo", "just now") }
        if s < 3600 { return L("hace \(s / 60) min", "\(s / 60) min ago") }
        if s < 86400 { return L("hace \(s / 3600) h", "\(s / 3600) h ago") }
        return L("hace \(s / 86400) d", "\(s / 86400) d ago")
    }
}

struct WindowRow: View {
    let window: QuotaWindow
    let now: Date
    let highlighted: Bool

    var body: some View {
        let rem = window.remaining(at: now)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.label)
                    .font(.callout.weight(highlighted ? .semibold : .regular))
                Spacer()
                if window.exhausted(at: now) {
                    Text(L("AGOTADA", "EXHAUSTED")).font(.caption2.bold()).foregroundStyle(.red)
                } else {
                    Text(L("\(Int(rem.rounded())) % libre", "\(Int(rem.rounded()))% free"))
                        .font(.callout).monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill(levelColor(rem).gradient)
                        .frame(width: max(rem > 0 ? 4 : 0, geo.size.width * rem / 100))
                }
            }
            .frame(height: 6)
            Text(resetText(rem))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func resetText(_ rem: Double) -> String {
        if window.isReset(at: now) { return L("Reiniciada · \(Int(rem.rounded())) % disponible", "Reset · \(Int(rem.rounded()))% available") }
        let used = L("\(Int(window.used(at: now).rounded())) % usado", "\(Int(window.used(at: now).rounded()))% used")
        guard let r = window.resetsAt else { return used }
        if window.resetIsUpperBound { return L("\(used) · se reinicia como tarde \(Fmt.clock(r, from: now))", "\(used) · resets by \(Fmt.clock(r, from: now)) at the latest") }
        return L("\(used) · se reinicia en \(Fmt.countdown(to: r, from: now)) (\(Fmt.clock(r, from: now)))", "\(used) · resets in \(Fmt.countdown(to: r, from: now)) (\(Fmt.clock(r, from: now)))")
    }
}

struct SettingsPanel: View {
    @ObservedObject var store: QuotaStore
    @State private var login = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Mostrar en la barra", "Show in menu bar")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(ProviderID.allCases) { id in
                    let on = store.visible.contains(id)
                    Button {
                        if on { store.visible.remove(id) } else { store.visible.insert(id) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(nsImage: Icons.icon(id)).resizable().frame(width: 16, height: 16)
                            Text(id == .codex ? "ChatGPT" : (id == .claude ? "Claude" : "Antigravity")).font(.caption)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(on ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.quaternary.opacity(0.5)), in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 1))
                        .opacity(on ? 1 : 0.6)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Text(L("Antigravity en la barra", "Antigravity in menu bar")).font(.callout)
                Spacer()
                Picker("", selection: $store.agPool) {
                    ForEach(AGPool.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }

            Toggle(L("Si se agota, mostrar cuánto falta para el reinicio", "When exhausted, show time until reset"), isOn: $store.showCountdownWhenEmpty)
            Toggle(L("Avisar con notificaciones (≤10 % y agotada)", "Notify me (≤10% and exhausted)"), isOn: $store.notificationsOn)
            Toggle(L("Abrir al iniciar sesión", "Open at login"), isOn: $login)
                .onChange(of: login) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { login = SMAppService.mainApp.status == .enabled }
                }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.callout)
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.background.secondary))
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}
