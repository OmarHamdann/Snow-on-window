import AppKit
import QuartzCore
import SwiftUI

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
        // What it does in the plane of the screen. Not `affineTransform()`, which gives up on
        // anything scaled as a whole, since that scales it in depth as well.
        let turned = shown.transform
        context.concatenate(CGAffineTransform(
            a: turned.m11, b: turned.m12, c: turned.m21, d: turned.m22, tx: turned.m41, ty: turned.m42
        ))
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
            let image = contents as! CGImage
            let part = shown.contentsRect
            if part == CGRect(x: 0, y: 0, width: 1, height: 1) || part.width <= 0 || part.height <= 0 {
                context.draw(image, in: shown.bounds)
            } else {
                // Only part of the picture is shown, stretched over the layer. The rest of it
                // lies beyond the edges of the layer, where it is not to be seen.
                let whole = CGSize(width: shown.bounds.width / part.width, height: shown.bounds.height / part.height)
                context.saveGState()
                context.clip(to: shown.bounds)
                context.draw(image, in: CGRect(
                    x: shown.bounds.minX - part.minX * whole.width, y: shown.bounds.minY - part.minY * whole.height,
                    width: whole.width, height: whole.height
                ))
                context.restoreGState()
            }
        }
        if let shape = shown as? CAShapeLayer, let path = shape.path {
            if let fill = shape.fillColor {
                context.addPath(path)
                context.setFillColor(fill)
                context.fillPath()
            }
            if let stroke = shape.strokeColor, shape.lineWidth > 0, shape.strokeEnd > shape.strokeStart {
                // Only the part of the line between its two ends, if it is not all of it.
                let whole = shape.strokeStart <= 0 && shape.strokeEnd >= 1
                context.addPath(whole ? path : Path(path).trimmedPath(from: shape.strokeStart, to: shape.strokeEnd).cgPath)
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
