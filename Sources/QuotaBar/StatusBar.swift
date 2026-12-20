import AppKit
import Combine
import SwiftUI

enum Icons {
    private static var cache: [ProviderID: NSImage] = [:]

    /// Icono de la app instalada (ChatGPT, Claude, Antigravity); si no está, un símbolo.
    static func icon(_ id: ProviderID) -> NSImage {
        if let c = cache[id] { return c }
        let img: NSImage
        if let path = id.appPaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            img = NSWorkspace.shared.icon(forFile: path)
        } else {
            img = NSImage(systemSymbolName: id.fallbackSymbol, accessibilityDescription: id.name) ?? NSImage()
        }
        cache[id] = img
        return img
    }
}

enum BarRenderer {
    static let height: CGFloat = 22

    static func image(_ segments: [BarSegment], refreshing: Bool = false) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let iconSize: CGFloat = 17      // los iconos de macOS traen margen propio
        let iconToText: CGFloat = 0
        let between: CGFloat = 5

        if segments.isEmpty {
            let img = NSImage(systemSymbolName: "hourglass", accessibilityDescription: "QuotaBar")!
            img.isTemplate = true
            return img
        }

        let widths = segments.map { ($0.text as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }
        let total = zip(segments, widths).reduce(CGFloat(0)) { $0 + iconSize + iconToText + $1.1 } + between * CGFloat(segments.count - 1)

        let img = NSImage(size: NSSize(width: total, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (seg, w) in zip(segments, widths) {
                let alpha: CGFloat = seg.dimmed ? 0.45 : 1
                let iconRect = NSRect(x: x, y: (height - iconSize) / 2, width: iconSize, height: iconSize)
                Icons.icon(seg.provider).draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: alpha)
                x += iconSize + iconToText

                let color: NSColor
                switch seg.level {
                case .ok: color = .labelColor
                case .warning: color = .systemOrange
                case .critical: color = .systemRed
                case .unknown: color = .secondaryLabelColor
                }
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.withAlphaComponent(alpha)]
                let size = (seg.text as NSString).size(withAttributes: attrs)
                (seg.text as NSString).draw(at: NSPoint(x: x, y: ((height - size.height) / 2).rounded() + 0.5), withAttributes: attrs)
                x += w + between
            }
            return true
        }
        img.isTemplate = false
        img.accessibilityDescription = segments.map { "\($0.provider.name) \($0.text)" }.joined(separator: ", ")
        return img
    }
}

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let store: QuotaStore
    private var item: NSStatusItem!
    private let popover = NSPopover()
    private var bag = Set<AnyCancellable>()
    private var appearanceObs: NSKeyValueObservation?
    private var monitor: Any?

    init(store: QuotaStore) {
        self.store = store
        super.init()
        let posKey = "NSStatusItem Preferred Position QuotaBarMain"
        if UserDefaults.standard.object(forKey: posKey) == nil {
            UserDefaults.standard.set(260.0, forKey: posKey)
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let host = NSHostingController(rootView: PopoverView(store: store))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        if let b = item.button {
            b.target = self
            b.action = #selector(toggle(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            b.imagePosition = .imageOnly
            // Redibuja al cambiar entre barra clara y oscura.
            appearanceObs = b.observe(\.effectiveAppearance) { [weak self] _, _ in
                Task { @MainActor in self?.render() }
            }
        }
        // En Macs con muesca, macOS oculta los iconos que no caben y los nuevos se colocan a la izquierda
        // (los primeros en desaparecer). La primera vez se coloca junto al reloj; luego se respeta
        // donde lo deje el usuario con ⌘+arrastrar.
        item.autosaveName = "QuotaBarMain"

        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.render() } }
            .store(in: &bag)
        render()
    }

    func render() {
        let img = BarRenderer.image(store.barSegments)
        item.button?.image = img
        item.button?.toolTip = store.barSegments.map { L("\($0.provider.name): \($0.text) de la cuota de 5 h", "\($0.provider.name): \($0.text) of 5-hour quota") }.joined(separator: "\n")
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            store.refreshAll()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverDidClose(_ notification: Notification) {}
}
