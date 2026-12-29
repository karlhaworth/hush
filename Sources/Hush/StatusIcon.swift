import AppKit
import HushCore

/// A white symbol on a filled rounded square: red when muted, green when live.
enum StatusIcon {
    static func color(for indicator: HushStatus.Indicator) -> NSColor {
        switch indicator {
        case .muted: NSColor(srgbRed: 0.84, green: 0.13, blue: 0.13, alpha: 1)
        case .live: NSColor(srgbRed: 0.10, green: 0.55, blue: 0.24, alpha: 1)
        case .warning: NSColor(srgbRed: 0.80, green: 0.40, blue: 0.00, alpha: 1)
        }
    }

    // The symbol changes too, so the state doesn't depend on telling red from green.
    private static func symbol(for indicator: HushStatus.Indicator) -> String {
        switch indicator {
        case .muted: "mic.slash.fill"
        case .live: "mic.fill"
        case .warning: "exclamationmark"
        }
    }

    static func description(for indicator: HushStatus.Indicator) -> String {
        switch indicator {
        case .muted: "Hush: muted"
        case .live: "Hush: not muted"
        case .warning: "Hush: a microphone needs attention"
        }
    }

    static func image(for indicator: HushStatus.Indicator) -> NSImage {
        let style = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        let glyph = NSImage(systemSymbolName: symbol(for: indicator), accessibilityDescription: nil)?
            .withSymbolConfiguration(style)
        let image = NSImage(size: NSSize(width: 26, height: 18), flipped: false) { bounds in
            color(for: indicator).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
            if let glyph {
                let origin = NSPoint(x: bounds.midX - glyph.size.width / 2, y: bounds.midY - glyph.size.height / 2)
                glyph.draw(in: NSRect(origin: origin, size: glyph.size))
            }
            return true
        }
        // A template image would be recolored to match the menu bar.
        image.isTemplate = false
        image.accessibilityDescription = description(for: indicator)
        return image
    }

    /// A small dot for an app's row in the menu.
    static func dot(for connection: AppConnection?) -> NSImage {
        let color: NSColor = switch connection {
        case .connected, .connectedByAPI: .systemGreen
        case .needsPermission, .notResponding: .systemOrange
        case nil, .notInstalled, .notOpen: .tertiaryLabelColor
        }
        return NSImage(size: NSSize(width: 10, height: 10), flipped: false) { bounds in
            color.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }
}
