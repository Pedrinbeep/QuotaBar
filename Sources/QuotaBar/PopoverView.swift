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
                Text("Cuota restante de tus IAs").font(.caption).foregroundStyle(.secondary)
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
            .help("Refrescar ahora")
            .keyboardShortcut("r")
        }
    }

    private var footer: some View {
        HStack {
            Button {
                withAnimation(.snappy) { showSettings.toggle() }
            } label: {
                Label("Ajustes", systemImage: showSettings ? "chevron.up" : "gearshape")
            }
            Spacer()
            Button("Salir") { NSApplication.shared.terminate(nil) }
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
                        Text(w.kind == .session ? "queda (5 h)" : "queda (\(w.label.lowercased()))")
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
                Text(store.refreshing.contains(id) ? "Consultando…" : "Sin datos")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func shortSource(_ st: ProviderStatus) -> String {
        switch st.source {
        case CodexProvider.liveSource, ClaudeProvider.liveSource, AntigravityProvider.liveSource: return st.stale ? "último dato" : "en vivo"
        case CodexProvider.localSource: return "sesiones locales"
        case ClaudeAppHistory.sourceName: return "historial de la app"
        default: return "último dato"
        }
    }

    private func relative(_ d: Date, now: Date) -> String {
        let s = Int(now.timeIntervalSince(d))
        if s < 60 { return "ahora mismo" }
        if s < 3600 { return "hace \(s / 60) min" }
        if s < 86400 { return "hace \(s / 3600) h" }
        return "hace \(s / 86400) d"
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
                    Text("AGOTADA").font(.caption2.bold()).foregroundStyle(.red)
                } else {
                    Text("\(Int(rem.rounded())) % libre")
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
        if window.isReset(at: now) { return "Reiniciada · \(Int(rem.rounded())) % disponible" }
        let used = "\(Int(window.used(at: now).rounded())) % usado"
        guard let r = window.resetsAt else { return used }
        if window.resetIsUpperBound { return "\(used) · se reinicia como tarde \(Fmt.clock(r, from: now))" }
        return "\(used) · se reinicia en \(Fmt.countdown(to: r, from: now)) (\(Fmt.clock(r, from: now)))"
    }
}

struct SettingsPanel: View {
    @ObservedObject var store: QuotaStore
    @State private var login = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mostrar en la barra").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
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
                Text("Antigravity en la barra").font(.callout)
                Spacer()
                Picker("", selection: $store.agPool) {
                    ForEach(AGPool.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }

            Toggle("Si se agota, mostrar cuánto falta para el reinicio", isOn: $store.showCountdownWhenEmpty)
            Toggle("Avisar con notificaciones (≤10 % y agotada)", isOn: $store.notificationsOn)
            Toggle("Abrir al iniciar sesión", isOn: $login)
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
