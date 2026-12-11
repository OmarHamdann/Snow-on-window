import AppKit
import CoreText
import ImageIO
import SnowCore

/// Makes postcards: pictures of the weather as the app itself has drawn it.
///
/// Nothing in a postcard is taken from the screen. It is put together from things the app
/// already has: its own painting of the scene for a backdrop; a blank pane of glass where
/// each window is, because the app knows where windows are and how big, and never what is in
/// them; and over those the weather and whatever is out in it, drawn again from the app's own
/// layers. That is why making one asks macOS for no permission.
enum PostcardMaker {
    /// Everything a postcard is made from, gathered at the moment it was asked for.
    struct Order: @unchecked Sendable {
        /// The weather and all that goes with it, on nothing: see-through wherever there is none.
        var overlay: CGImage
        /// The size of the screen, in points.
        var size: CGSize
        /// Pixels for each point.
        var scale: CGFloat
        var effect: EffectKind
        /// The hour the backdrop is painted at.
        var sky: SkyLook
        var panes: [Postcard.Pane]
        /// The Dock, as another pane: in points from the bottom-left corner of the screen.
        var dock: CGRect?
        /// What is written under the picture.
        var caption: String
    }

    /// Puts a postcard together. It takes a moment, mostly over the painting, and can be done
    /// off the main thread.
    static func compose(_ order: Order) -> CGImage? {
        let card = Postcard.cardSize(forPicture: order.size)
        let width = Int((card.width * order.scale).rounded())
        let height = Int((card.height * order.scale).rounded())
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.scaleBy(x: order.scale, y: order.scale)

        // The card.
        context.setFillColor(CGColor(srgbRed: 0.985, green: 0.98, blue: 0.965, alpha: 1))
        context.fill(CGRect(origin: .zero, size: card))

        let picture = CGRect(origin: Postcard.pictureOrigin, size: order.size)
        context.saveGState()
        context.clip(to: picture)
        context.translateBy(x: picture.minX, y: picture.minY)
        let frame = CGRect(origin: .zero, size: order.size)
        let pixels = CGSize(width: order.size.width * order.scale, height: order.size.height * order.scale)
        let painting = WallpaperPainter.paint(order.effect, sky: order.sky, pixelSize: pixels)
        let backdrop = {
            if let painting {
                context.draw(painting, in: frame)
            } else {
                context.setFillColor(CGColor(srgbRed: 0.10, green: 0.13, blue: 0.20, alpha: 1))
                context.fill(frame)
            }
        }
        backdrop()
        for pane in order.panes {
            drawPane(pane.frame, radius: pane.isWidget ? 20 : 10, hasTitle: !pane.isWidget, in: context, backdrop: backdrop)
        }
        // The Dock stands in front of every window.
        if let dock = order.dock { drawPane(dock, radius: 18, hasTitle: false, in: context, backdrop: backdrop) }
        context.draw(order.overlay, in: frame)
        context.restoreGState()

        // A fine line round the picture, as a print has where it meets its mount.
        context.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.16))
        context.setLineWidth(0.5)
        context.stroke(picture.insetBy(dx: -0.25, dy: -0.25))

        if !order.caption.isEmpty {
            let font = CTFontCreateUIFontForLanguage(.system, 14, nil) ?? CTFontCreateWithName("Helvetica" as CFString, 14, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                    CGColor(srgbRed: 0.27, green: 0.29, blue: 0.34, alpha: 1),
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: order.caption, attributes: attributes))
            let bounds = CTLineGetBoundsWithOptions(line, [])
            context.textMatrix = .identity
            context.textPosition = CGPoint(
                x: card.width / 2 - bounds.midX,
                y: Postcard.foot / 2 - bounds.midY
            )
            CTLineDraw(line, context)
        }
        return context.makeImage()
    }

    /// One pane of glass: the backdrop shows through it, a little paler, and it throws a soft
    /// shadow on whatever is behind. Like the window it stands for it hides what is behind it,
    /// so however many windows are heaped up the picture is never paler than through one.
    /// - Parameter backdrop: Draws the painting over the whole picture.
    private static func drawPane(
        _ rect: CGRect, radius: CGFloat, hasTitle: Bool, in context: CGContext, backdrop: () -> Void
    ) {
        guard rect.width > 2, rect.height > 2 else { return }
        let corner = min(radius, rect.width / 2, rect.height / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

        // The shadow falls round the pane, not through it: the pane is glass, and a shadow
        // seen through it would only make it look dirty.
        context.saveGState()
        context.addRect(rect.insetBy(dx: -80, dy: -80))
        context.addPath(path)
        context.clip(using: .evenOdd)
        context.setShadow(
            offset: CGSize(width: 0, height: -6 * context.ctm.a), blur: 18 * context.ctm.a,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22)
        )
        context.addPath(path)
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.clip()
        backdrop()
        context.setFillColor(CGColor(srgbRed: 0.96, green: 0.97, blue: 1, alpha: 0.20))
        context.fill(rect)
        if hasTitle, rect.height > 60 {
            // Where a window has its title: a strip along the top, a shade paler.
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.13))
            context.fill(CGRect(x: rect.minX, y: rect.maxY - 28, width: rect.width, height: 28))
        }
        context.restoreGState()
        context.addPath(path)
        context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.42))
        context.setLineWidth(1)
        context.strokePath()
    }

    /// Saves a postcard as a JPEG. Returns whether it was written.
    static func write(_ image: CGImage, to url: URL) -> Bool {
        WallpaperPainter.write(image, to: url)
    }
}
