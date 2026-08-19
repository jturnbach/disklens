import SwiftUI
import AppKit

// The user's appearance preference. `.system` means "whatever macOS is set
// to" and is the default — it maps to a nil ColorScheme/NSAppearance, which
// is SwiftUI's and AppKit's way of saying "inherit".
enum AppTheme: String, CaseIterable {
    case system, light, dark

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light:  return NSAppearance(named: .aqua)
        case .dark:   return NSAppearance(named: .darkAqua)
        }
    }

    // Toolbar chip cycles in this order.
    var next: AppTheme {
        switch self {
        case .system: return .light
        case .light:  return .dark
        case .dark:   return .system
        }
    }

    var label: String {
        switch self {
        case .system: return "System"
        case .light:  return "Light"
        case .dark:   return "Dark"
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light:  return "sun.max.fill"
        case .dark:   return "moon.fill"
        }
    }

    var helpText: String {
        switch self {
        case .system: return "Appearance: System — click for Light"
        case .light:  return "Appearance: Light — click for Dark"
        case .dark:   return "Appearance: Dark — click for System"
        }
    }
}

// Resolves `.system` against what macOS is actually showing right now. The
// treemap renderers draw into a bitmap off the view hierarchy, so they can't
// read the SwiftUI environment — they need a concrete light/dark answer.
extension AppTheme {
    var resolvedScheme: ColorScheme {
        if let s = colorScheme { return s }
        let name = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        return name == .darkAqua ? .dark : .light
    }
}

// Palette for everything the treemap draws itself. Kept in one place so the
// bitmap renderer (CoreGraphics/NSColor) and the live Canvas overlay
// (SwiftUI/Color) can never drift apart.
enum TreemapPalette {
    // Backdrop behind the tiles; also the CALayer background so resizing
    // never flashes the wrong color.
    static func backdrop(_ scheme: ColorScheme) -> NSColor {
        scheme == .dark
            ? NSColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1)
            : NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1)
    }

    // Cushion shading. On light the tiles sit on white, so the raised
    // highlight and the drop shadow both ease off — full-strength values
    // read as glare and grime respectively.
    static func cushionHighlight(_ scheme: ColorScheme) -> CGFloat {
        scheme == .dark ? 0.55 : 0.45
    }

    static func cushionShadow(_ scheme: ColorScheme) -> CGFloat {
        scheme == .dark ? 0.45 : 0.30
    }

    static func tileBorder(_ scheme: ColorScheme) -> CGFloat {
        scheme == .dark ? 0.55 : 0.22
    }

    // Hover/zoom label text and the pill behind it.
    static func labelText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : Color(white: 0.10)
    }

    static func labelPill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.black.opacity(0.75)
            : Color.white.opacity(0.85)
    }

    // Halo behind text drawn straight onto tiles — opposite the text color
    // so the label stays legible over any file-type hue.
    static func labelHalo(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.black.opacity(0.55)
            : Color.white.opacity(0.65)
    }

    // Selection is a two-tone stroke: a wide contrast pass under a narrow
    // bright pass. The pair inverts between themes.
    static func selectionUnder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : .white
    }

    static func selectionOver(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : .black
    }

    // The cushion shader. Lives here rather than in TreemapRenderer so it
    // sits next to the constants it reads — the highlight/shadow/border
    // strengths above are meaningless apart from this function.
    nonisolated static func drawCushion(ctx: CGContext,
                                        rect: CGRect,
                                        color: NSColor,
                                        scheme: ColorScheme) {
        if rect.width < 1 || rect.height < 1 { return }
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)

        // Skip cushion shading on sub-pixel tiles — invisible anyway.
        guard rect.width > 3 && rect.height > 3 else { return }

        let space = CGColorSpaceCreateDeviceRGB()

        // Top-left highlight.
        let hi = TreemapPalette.cushionHighlight(scheme)
        let highlightColors = [
            NSColor(white: 1, alpha: hi).cgColor,
            NSColor(white: 1, alpha: hi * 0.145).cgColor,
            NSColor(white: 1, alpha: 0.0).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: space,
                                 colors: highlightColors,
                                 locations: [0, 0.5, 1]) {
            ctx.saveGState()
            ctx.addRect(rect)
            ctx.clip()
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.minX + rect.width * 0.55,
                             y: rect.minY + rect.height * 0.55),
                options: [])
            ctx.restoreGState()
        }

        // Bottom-right shadow.
        let sh = TreemapPalette.cushionShadow(scheme)
        let shadowColors = [
            NSColor(white: 0, alpha: 0.0).cgColor,
            NSColor(white: 0, alpha: sh * 0.222).cgColor,
            NSColor(white: 0, alpha: sh).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: space,
                                 colors: shadowColors,
                                 locations: [0, 0.5, 1]) {
            ctx.saveGState()
            ctx.addRect(rect)
            ctx.clip()
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: rect.minX + rect.width * 0.45,
                               y: rect.minY + rect.height * 0.45),
                end: CGPoint(x: rect.maxX, y: rect.maxY),
                options: [])
            ctx.restoreGState()
        }

        // Border.
        ctx.setStrokeColor(
            NSColor(white: 0, alpha: TreemapPalette.tileBorder(scheme)).cgColor)
        ctx.setLineWidth(0.5)
        ctx.stroke(rect)
    }
}
