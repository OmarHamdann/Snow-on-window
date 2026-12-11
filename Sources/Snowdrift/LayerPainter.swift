import AppKit
import QuartzCore

/// Draws a tree of layers into a picture by hand, as it looks at this instant.
///
/// The system's own `render(in:)` draws layers where they are set to be, not where an animation
/// is showing them, and so is of no use for anything that moves. This goes down the tree and
/// draws each layer where it is being shown: its picture or its shape, turned, scaled and faded
/// as it is at that moment. It understands plain layers with a picture and shape layers, and a
/// mask made of solid pieces, which is all that the things drawn this way are made of.
@MainActor
enum LayerPainter {
    /// - Parameter fade: How see-through everything above this layer already makes it.
    static func draw(_ layer: CALayer, in context: CGContext, fade: CGFloat = 1) {
        let shown = layer.presentation() ?? layer
        let alpha = fade * CGFloat(shown.opacity)
        guard !shown.isHidden, alpha > 0.004 else { return }

        context.saveGState()
        context.translateBy(x: shown.position.x, y: shown.position.y)
        context.concatenate(shown.affineTransform())
        context.translateBy(
            x: -shown.bounds.width * shown.anchorPoint.x - shown.bounds.minX,
            y: -shown.bounds.height * shown.anchorPoint.y - shown.bounds.minY
        )
        if shown.masksToBounds { context.clip(to: shown.bounds) }
        if let mask = layer.mask {
            // Only what the solid pieces of the mask cover is to be seen.
            let pieces = (mask.sublayers ?? [])
                .filter { CGFloat(($0.presentation() ?? $0).opacity) > 0.5 && !$0.isHidden }
                .map { $0.frame.offsetBy(dx: mask.frame.minX, dy: mask.frame.minY) }
            guard !pieces.isEmpty else {
                context.restoreGState()
                return
            }
            context.clip(to: pieces)
        }
        context.setAlpha(alpha)

        if let colour = shown.backgroundColor {
            context.setFillColor(colour)
            context.fill(shown.bounds)
        }
        if let contents = shown.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID {
            // swiftlint:disable:next force_cast
            context.draw(contents as! CGImage, in: shown.bounds)
        }
        if let shape = shown as? CAShapeLayer, let path = shape.path {
            if let fill = shape.fillColor {
                context.addPath(path)
                context.setFillColor(fill)
                context.fillPath()
            }
            if let stroke = shape.strokeColor, shape.lineWidth > 0 {
                context.addPath(path)
                context.setStrokeColor(stroke)
                context.setLineWidth(shape.lineWidth)
                context.setLineCap(shape.lineCap == .round ? .round : .butt)
                context.setLineJoin(shape.lineJoin == .round ? .round : .miter)
                if let dashes = shape.lineDashPattern {
                    context.setLineDash(phase: shape.lineDashPhase, lengths: dashes.map { CGFloat(truncating: $0) })
                }
                context.strokePath()
            }
        }

        // Back to front. The system draws by z first and then by the order they were added.
        let children = (layer.sublayers ?? []).enumerated().sorted {
            ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset)
        }
        for child in children { draw(child.element, in: context, fade: alpha) }
        context.restoreGState()
    }
}
