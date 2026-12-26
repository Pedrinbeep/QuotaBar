import Foundation

/// Renueva la sesión de Claude Code sin que el usuario abra Terminal.
/// Ejecuta en segundo plano el propio Claude Code con `/usage`, un comando local que no llama
/// a ningún modelo (0 tokens). Si la sesión caducó, es Claude Code quien la renueva y la guarda
/// en el Llavero; QuotaBar nunca usa ni escribe el token de renovación.
actor ClaudeRenewer {
    static let shared = ClaudeRenewer()

    enum Outcome { case ran, notInstalled, failed, waiting }

    private var failures = 0
    private var nextAttempt = Date.distantPast

    /// Tras un fallo espera 2, 5 y luego 15 min, para no lanzar procesos sin parar.
    func renew(force: Bool = false) async -> Outcome {
        guard force || Date() >= nextAttempt else { return .waiting }
        guard let cli = Self.findCLI() else { return .notInstalled }
        // Se reserva antes de esperar: el actor admite otras llamadas mientras corre el proceso.
        nextAttempt = Date().addingTimeInterval(120)
        return await Task.detached { Self.run(cli) }.value ? .ran : .failed
    }

    /// `ok`: si después de ejecutar Claude Code el token ya es válido.
    func report(ok: Bool) {
        failures = ok ? 0 : failures + 1
        let wait: TimeInterval = ok ? 0 : [120, 300, 900][min(failures, 3) - 1]
        nextAttempt = Date().addingTimeInterval(wait)
    }

    static func findCLI() -> URL? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var candidates = [".local/bin/claude", ".claude/local/claude", ".npm-global/bin/claude", ".bun/bin/claude"]
            .map { home.appendingPathComponent($0) }
        candidates += ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"].map { URL(fileURLWithPath: $0) }
        // Copia que instala la app de escritorio: claude-code/<versión>/[<id>/]claude.app
        let bundled = home.appendingPathComponent("Library/Application Support/Claude/claude-code")
        let newestFirst: (URL, URL) -> Bool = {
            $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending
        }
        func children(_ u: URL) -> [URL] { (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] }
        for version in children(bundled).sorted(by: newestFirst) {
            for dir in [version] + children(version) {
                candidates.append(dir.appendingPathComponent("claude.app/Contents/MacOS/claude"))
            }
        }
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }
    }

    private static func run(_ cli: URL) -> Bool {
        let home = NSHomeDirectory()
        let p = Process()
        p.executableURL = cli
        // --safe-mode: sin hooks, plugins ni servidores MCP del usuario.
        p.arguments = ["-p", "/usage", "--safe-mode", "--no-session-persistence", "--output-format", "json"]
        // Entorno mínimo: sin claves ANTHROPIC_* que hagan usar otra cuenta.
        p.environment = [
            "HOME": home, "USER": NSUserName(), "TMPDIR": NSTemporaryDirectory(),
            "PATH": "\(cli.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        // Carpeta propia y vacía, para no leer la configuración de ningún proyecto.
        let cwd = FileManager.default.temporaryDirectory.appendingPathComponent("QuotaBar", isDirectory: true)
        try? FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)
        p.currentDirectoryURL = cwd
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch { return false }
        if done.wait(timeout: .now() + 45) == .timedOut {
            p.terminate()
            if done.wait(timeout: .now() + 3) == .timedOut { kill(p.processIdentifier, SIGKILL) }
            return false
        }
        return p.terminationStatus == 0
    }
}
