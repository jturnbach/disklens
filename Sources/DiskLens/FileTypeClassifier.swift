import Foundation
import SwiftUI
import AppKit

// Maps file extensions to stable, human-recognizable colors used in both the
// treemap and the legend panel. Each category carries a light and a dark
// variant — the cushion shader will darken whichever it's handed.
enum FileCategory: String, CaseIterable, Hashable {
    case video, audio, image, document, code, archive, app, data, system, other

    var displayName: String {
        switch self {
        case .video: return "Video"
        case .audio: return "Audio"
        case .image: return "Image"
        case .document: return "Document"
        case .code: return "Code"
        case .archive: return "Archive"
        case .app: return "Application"
        case .data: return "Data"
        case .system: return "System"
        case .other: return "Other"
        }
    }

    // Single source of truth for the palette. Both `color` (SwiftUI) and
    // `nsColor` (CoreGraphics) derive from this, so the legend and the
    // treemap can never disagree about what "Video" looks like.
    //
    // The dark values are tuned for the near-black treemap backdrop. On the
    // near-white light backdrop those same values wash out — yellow and
    // green worst of all — so light gets its own hand-tuned table that
    // deepens each hue rather than mechanically darkening it.
    typealias RGB = (r: Double, g: Double, b: Double)

    func rgb(_ scheme: ColorScheme) -> RGB {
        scheme == .dark ? darkRGB : lightRGB
    }

    private var darkRGB: RGB {
        switch self {
        case .video:    return (0.95, 0.30, 0.45)
        case .audio:    return (0.90, 0.55, 0.20)
        case .image:    return (0.95, 0.80, 0.20)
        case .document: return (0.35, 0.75, 0.95)
        case .code:     return (0.40, 0.85, 0.50)
        case .archive:  return (0.65, 0.40, 0.85)
        case .app:      return (0.30, 0.55, 0.95)
        case .data:     return (0.20, 0.80, 0.75)
        case .system:   return (0.60, 0.60, 0.65)
        case .other:    return (0.75, 0.50, 0.55)
        }
    }

    private var lightRGB: RGB {
        switch self {
        case .video:    return (0.86, 0.20, 0.36)
        case .audio:    return (0.82, 0.45, 0.10)
        case .image:    return (0.80, 0.62, 0.08)
        case .document: return (0.20, 0.58, 0.82)
        case .code:     return (0.22, 0.65, 0.35)
        case .archive:  return (0.55, 0.30, 0.76)
        case .app:      return (0.20, 0.44, 0.86)
        case .data:     return (0.10, 0.62, 0.58)
        case .system:   return (0.48, 0.48, 0.54)
        case .other:    return (0.64, 0.38, 0.44)
        }
    }

    func color(_ scheme: ColorScheme) -> Color {
        let c = rgb(scheme)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    // AppKit sibling of `color`, used by CoreGraphics rendering into a
    // CGContext (Color → CGColor isn't available until macOS 14).
    func nsColor(_ scheme: ColorScheme) -> NSColor {
        let c = rgb(scheme)
        return NSColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
    }
}

enum FileTypeClassifier {
    static let map: [String: FileCategory] = [
        // Video
        "mov": .video, "mp4": .video, "m4v": .video, "avi": .video, "mkv": .video,
        "wmv": .video, "flv": .video, "webm": .video, "mpg": .video, "mpeg": .video,
        "vob": .video,
        // Audio
        "mp3": .audio, "m4a": .audio, "aac": .audio, "wav": .audio, "flac": .audio,
        "ogg": .audio, "aiff": .audio, "aif": .audio, "alac": .audio, "opus": .audio,
        // Image
        "jpg": .image, "jpeg": .image, "png": .image, "gif": .image, "bmp": .image,
        "tif": .image, "tiff": .image, "heic": .image, "webp": .image, "svg": .image,
        "raw": .image, "psd": .image, "ai": .image, "icns": .image, "ico": .image,
        // Document
        "pdf": .document, "doc": .document, "docx": .document, "odt": .document,
        "rtf": .document, "txt": .document, "md": .document, "pages": .document,
        "xls": .document, "xlsx": .document, "numbers": .document, "csv": .document,
        "ppt": .document, "pptx": .document, "keynote": .document, "key": .document,
        "epub": .document, "mobi": .document,
        // Code
        "swift": .code, "m": .code, "mm": .code, "h": .code, "c": .code, "cpp": .code,
        "cc": .code, "hpp": .code, "java": .code, "kt": .code, "py": .code, "rb": .code,
        "go": .code, "rs": .code, "js": .code, "ts": .code, "jsx": .code, "tsx": .code,
        "html": .code, "css": .code, "scss": .code, "sh": .code, "zsh": .code,
        "json": .code, "xml": .code, "yaml": .code, "yml": .code, "toml": .code,
        // Archive
        "zip": .archive, "tar": .archive, "gz": .archive, "bz2": .archive, "xz": .archive,
        "7z": .archive, "rar": .archive, "dmg": .archive, "iso": .archive, "pkg": .archive,
        // App
        "app": .app, "framework": .app, "bundle": .app, "kext": .app, "plugin": .app,
        "xpc": .app, "exe": .app, "msi": .app,
        // Data
        "db": .data, "sqlite": .data, "sqlite3": .data, "sql": .data, "parquet": .data,
        "avro": .data, "pbxproj": .data, "plist": .data, "log": .data,
        // System
        "dylib": .system, "so": .system, "a": .system, "o": .system, "cache": .system,
        "tmp": .system,
    ]

    static func category(for node: FileNode) -> FileCategory {
        if node.isDirectory { return .other }
        let ext = (node.name as NSString).pathExtension.lowercased()
        if ext.isEmpty { return .other }
        return map[ext] ?? .other
    }
}
