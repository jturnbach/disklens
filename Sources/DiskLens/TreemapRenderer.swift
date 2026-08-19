import Foundation
import AppKit
import SwiftUI

// Renders the squarified treemap into a CGImage once, off the SwiftUI
// render path. A CALayer with contentsGravity = .resize then stretches the
// cached image natively during live window resize — no Canvas re-invocation,
// no .drawingGroup() rasterization, no per-frame rect allocations.
@MainActor
final class TreemapRenderer: ObservableObject {
    // The rendered bitmap. Published so TreemapLayerView sees updates.
    @Published private(set) var image: CGImage? = nil

    // Logical rects in the cached layout's coordinate space. The hit layer
    // reads these directly and scales click coordinates lazily.
    private(set) var cachedRects: [TreemapRect] = []
    private(set) var cachedLayoutSize: CGSize = .zero

    private var cachedRootId: ObjectIdentifier? = nil
    private var cachedMutationToken: Int = -1
    private var cachedScheme: ColorScheme? = nil
    private var debounceTask: Task<Void, Never>? = nil

    func requestLayout(root: FileNode?,
                       size: CGSize,
                       mutationToken: Int,
                       scheme: ColorScheme,
                       immediate: Bool) {
        let rootId = root.map { ObjectIdentifier($0) }
        let tokenChanged = cachedMutationToken != mutationToken
        let rootChanged = cachedRootId != rootId
        let sizeChanged = cachedLayoutSize != size
        // Theme colors are baked into the bitmap, so an appearance change
        // has to force a re-render or the stale image survives.
        let schemeChanged = cachedScheme != scheme
        let everRendered = image != nil && cachedLayoutSize != .zero

        // Nothing to do if nothing actually changed.
        if !tokenChanged && !rootChanged && !sizeChanged && !schemeChanged
            && everRendered {
            return
        }

        debounceTask?.cancel()

        // First render, root change, tree mutation, or theme switch: go
        // synchronously so the user never sees an empty or stale canvas.
        if !everRendered || rootChanged || tokenChanged || schemeChanged
            || immediate {
            performLayoutAndRender(root: root,
                                   size: size,
                                   mutationToken: mutationToken,
                                   scheme: scheme)
            return
        }

        // Size-only changes (live window resize): debounce 1 s so we skip
        // the expensive layout+render entirely until the user stops
        // dragging. The CALayer keeps stretching the old image in the
        // meantime, which is cheap.
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            self?.performLayoutAndRender(root: root,
                                         size: size,
                                         mutationToken: mutationToken,
                                         scheme: scheme)
        }
    }

    private func performLayoutAndRender(root: FileNode?,
                                        size: CGSize,
                                        mutationToken: Int,
                                        scheme: ColorScheme) {
        guard size.width > 1, size.height > 1 else { return }
        cachedScheme = scheme
        guard let root = root else {
            cachedRects = []
            cachedLayoutSize = size
            cachedRootId = nil
            cachedMutationToken = mutationToken
            image = nil
            return
        }
        let bounds = CGRect(origin: .zero, size: size)
        let rects = SquarifiedTreemap.layout(root: root, in: bounds)
        cachedRects = rects
        cachedLayoutSize = size
        cachedRootId = ObjectIdentifier(root)
        cachedMutationToken = mutationToken

        // Extract Sendable inputs before dropping the FileNode references
        // and go off-main. 3 k gradient fills cost ~30-80 ms; doing it off
        // the UI thread keeps clicks snappy.
        let renderables: [Renderable] = rects.map {
            Renderable(rect: $0.rect,
                       color: FileTypeClassifier.category(for: $0.node)
                           .nsColor(scheme))
        }
        let renderSize = size
        let token = mutationToken
        Task.detached(priority: .userInitiated) { [weak self] in
            let cgImage = Self.render(renderables: renderables,
                                       size: renderSize,
                                       scheme: scheme)
            await self?.applyRenderedImage(cgImage,
                                            token: token,
                                            size: renderSize,
                                            scheme: scheme)
        }
    }

    private func applyRenderedImage(_ cgImage: CGImage?,
                                     token: Int,
                                     size: CGSize,
                                     scheme: ColorScheme) {
        guard cachedMutationToken == token,
              cachedLayoutSize == size,
              cachedScheme == scheme else {
            return
        }
        image = cgImage
    }

    // MARK: - Rendering

    private struct Renderable: @unchecked Sendable {
        let rect: CGRect
        let color: NSColor
    }

    nonisolated private static func render(renderables: [Renderable],
                                             size: CGSize,
                                             scheme: ColorScheme) -> CGImage? {
        let pxW = max(1, Int(size.width.rounded()))
        let pxH = max(1, Int(size.height.rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // CG is bottom-left origin; flip so our rects (top-left origin)
        // draw upright.
        ctx.translateBy(x: 0, y: CGFloat(pxH))
        ctx.scaleBy(x: 1, y: -1)

        // Backdrop so tiny gaps read as separators.
        ctx.setFillColor(TreemapPalette.backdrop(scheme).cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))

        for r in renderables {
            TreemapPalette.drawCushion(ctx: ctx,
                                       rect: r.rect,
                                       color: r.color,
                                       scheme: scheme)
        }

        return ctx.makeImage()
    }
}

// NSView wrapper backed by a plain CALayer. Setting layer.contents to a
// CGImage + contentsGravity = .resize makes macOS stretch the cached pixels
// on the GPU as the view resizes — no drawRect, no SwiftUI invocation. This
// is the single fastest way to display a scalable bitmap on macOS.
struct TreemapLayerView: NSViewRepresentable {
    let image: CGImage?
    let scheme: ColorScheme

    func makeNSView(context: Context) -> TreemapNSLayerView {
        let v = TreemapNSLayerView()
        v.wantsLayer = true
        v.layerContentsRedrawPolicy = .never
        v.setupLayer(scheme: scheme)
        return v
    }

    func updateNSView(_ view: TreemapNSLayerView, context: Context) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer?.contents = image
        // Repainted here as well as at setup: the layer shows through
        // during live resize, so a stale backdrop would flash the previous
        // theme until the next bitmap lands.
        view.layer?.backgroundColor =
            TreemapPalette.backdrop(scheme).cgColor
        CATransaction.commit()
    }
}

final class TreemapNSLayerView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override var isFlipped: Bool { true }

    func setupLayer(scheme: ColorScheme) {
        layer = CALayer()
        layer?.contentsGravity = .resize
        layer?.magnificationFilter = .linear
        layer?.minificationFilter = .linear
        layer?.backgroundColor = TreemapPalette.backdrop(scheme).cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
