import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = QuotaStore()
    var controller: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = StatusBarController(store: store)
        store.start()
    }
}

// Modo depuración: `QuotaBar --dump` imprime lo que lee de cada fuente.
if CommandLine.arguments.contains("--dump") {
    Task {
        let st = [await CodexProvider.fetch(), await ClaudeProvider.fetch(previous: nil), await AntigravityProvider.fetch()]
        for p in st {
            print("== \(p.provider.name) | plan: \(p.plan ?? "-") | fuente: \(p.source ?? "-") | error: \(p.error ?? "-")")
            for w in p.windows {
                print("   \(w.label): queda \(Int(w.remaining().rounded()))% · reinicio \(w.resetsAt.map { Fmt.clock($0) } ?? "-")")
            }
        }
        exit(0)
    }
    RunLoop.main.run()
}

// Modo depuración: `QuotaBar --renew` ejecuta ahora la renovación en segundo plano de Claude Code.
if CommandLine.arguments.contains("--renew") {
    Task {
        print("CLI: \(ClaudeRenewer.findCLI()?.path ?? "-")")
        print("Resultado: \(await ClaudeRenewer.shared.renew(force: true))")
        exit(0)
    }
    RunLoop.main.run()
}

// Modo captura: `QuotaBar --render <carpeta>` guarda la barra y el panel como PNG (para revisar el diseño).
if let i = CommandLine.arguments.firstIndex(of: "--render"), i + 1 < CommandLine.arguments.count {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    _ = NSApplication.shared
    MainActor.assumeIsolated {
        let store = QuotaStore()
        Task { @MainActor in
            for id in ProviderID.allCases { await store.refresh(id) }
            for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
                    let bar = BarRenderer.image(store.barSegments)
                    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bar.size.width * 2), pixelsHigh: 44, bitsPerSample: 8,
                                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                    rep.size = bar.size
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                    (appearance == .darkAqua ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
                    NSRect(origin: .zero, size: bar.size).fill()
                    bar.draw(in: NSRect(origin: .zero, size: bar.size))
                    NSGraphicsContext.restoreGraphicsState()
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("bar-\(name).png"))

                    let view = PopoverView(store: store)
                        .background(appearance == .darkAqua ? Color(white: 0.16) : Color(white: 0.97))
                        .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light)
                    let r = ImageRenderer(content: view)
                    r.scale = 2
                    if let cg = r.cgImage {
                        try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                            .write(to: dir.appendingPathComponent("popover-\(name).png"))
                    }
                }
            }
            exit(0)
        }
    }
    RunLoop.main.run()
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
