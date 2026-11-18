// Draws Snowdrift's app icon and writes it as Support/AppIcon.icns.
//
//   swift Scripts/make-icon.swift [output.icns] [preview.png]
//
// The icon is drawn entirely in code below: a snowflake in a winter night sky over a window with
// snow settled along its top edge. Run this again after changing the drawing; the build script
// only copies the finished .icns into the app.
import AppKit
import CoreGraphics
import Foundation
import ImageIO

let arguments = CommandLine.arguments
let output = URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : "Support/AppIcon.icns")
let preview = arguments.count > 2 ? URL(fileURLWithPath: arguments[2]) : nil

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func makeContext(_ size: Int) -> CGContext {
    CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

/// A smooth line through `points`, for drifts and piles.
func smoothPath(through points: [CGPoint]) -> CGMutablePath {
    let path = CGMutablePath()
    guard points.count > 1 else { return path }
    path.move(to: points[0])
    for index in 1..<points.count {
        let previous = points[index - 1]
        let current = points[index]
        let middle = (previous.x + current.x) / 2
        path.addCurve(
            to: current,
            control1: CGPoint(x: middle, y: previous.y),
            control2: CGPoint(x: middle, y: current.y)
        )
    }
    return path
}

/// The full-size drawing, 1024 pixels square. The origin is at the bottom left.
func drawMaster() -> CGImage {
    let context = makeContext(1024)

    // The standard Mac icon shape: a rounded square inset from the canvas, with a soft shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: color(0x000000, 0.32))
    context.addPath(shape)
    context.setFillColor(color(0x1A2A5E))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()

    // Night sky, deep at the top and paler toward the horizon.
    let sky = CGGradient(
        colorsSpace: space,
        colors: [color(0x131C47), color(0x23407F), color(0x4C86C6)] as CFArray,
        locations: [0, 0.5, 1]
    )!
    context.drawLinearGradient(
        sky, start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: []
    )

    // A glow behind the snowflake.
    let glow = CGGradient(
        colorsSpace: space,
        colors: [color(0xBFD9FF, 0.42), color(0xBFD9FF, 0)] as CFArray,
        locations: [0, 1]
    )!
    context.drawRadialGradient(
        glow, startCenter: CGPoint(x: 512, y: 700), startRadius: 0,
        endCenter: CGPoint(x: 512, y: 700), endRadius: 330, options: []
    )

    // Falling snow: a scatter of soft dots, larger ones nearer.
    let flakes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (212, 812, 13, 0.85), (300, 668, 8, 0.6), (188, 590, 10, 0.7), (262, 500, 7, 0.55),
        (372, 842, 7, 0.55), (706, 850, 10, 0.75), (812, 760, 14, 0.9), (742, 640, 8, 0.6),
        (846, 568, 9, 0.7), (780, 486, 7, 0.5), (640, 880, 6, 0.5), (156, 700, 6, 0.5),
        (880, 668, 6, 0.5), (330, 760, 5, 0.45), (690, 742, 5, 0.45),
    ]
    for (x, y, radius, alpha) in flakes {
        context.setFillColor(color(0xFFFFFF, alpha))
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    // A window, seen from the front, standing in the snow.
    let window = CGRect(x: 232, y: 60, width: 560, height: 372)
    let windowShape = CGPath(roundedRect: window, cornerWidth: 40, cornerHeight: 40, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: color(0x060B24, 0.45))
    context.addPath(windowShape)
    context.setFillColor(color(0xDCE9FB))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(windowShape)
    context.clip()
    let glass = CGGradient(
        colorsSpace: space,
        colors: [color(0xF4F8FF), color(0xC9DCF5)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        glass, start: CGPoint(x: 512, y: window.maxY), end: CGPoint(x: 512, y: window.minY), options: []
    )
    // Title bar, and a few plain lines standing in for the window's contents.
    context.setFillColor(color(0x9DB7DD, 0.55))
    context.fill(CGRect(x: window.minX, y: window.maxY - 84, width: window.width, height: 84))
    context.setFillColor(color(0x7F9CC8, 0.5))
    for (index, width) in [300.0, 380.0, 240.0].enumerated() {
        let y = window.maxY - 150 - CGFloat(index) * 58
        let bar = CGRect(x: window.minX + 56, y: y, width: CGFloat(width), height: 24)
        context.addPath(CGPath(roundedRect: bar, cornerWidth: 12, cornerHeight: 12, transform: nil))
        context.fillPath()
    }
    context.restoreGState()

    // Snow settled along the window's top edge.
    let top = window.maxY
    // It starts and ends inside the window's rounded corners, and its underside sags a little over the edge.
    let left = window.minX + 36
    let right = window.maxX - 36
    var pilePoints: [CGPoint] = [CGPoint(x: left, y: top - 4)]
    let heights: [CGFloat] = [30, 58, 46, 72, 54, 78, 56, 66, 40, 26]
    let step = (right - left) / CGFloat(heights.count + 1)
    for (index, height) in heights.enumerated() {
        pilePoints.append(CGPoint(x: left + step * CGFloat(index + 1), y: top + height))
    }
    pilePoints.append(CGPoint(x: right, y: top - 4))
    // Back along the underside, right to left.
    let sags: [CGFloat] = [-20, -12, -24, -14, -22, -10, -18]
    let underStep = (right - left) / CGFloat(sags.count + 1)
    for (index, sag) in sags.enumerated() {
        pilePoints.append(CGPoint(x: right - underStep * CGFloat(index + 1), y: top + sag))
    }
    pilePoints.append(CGPoint(x: left, y: top - 4))
    let pile = smoothPath(through: pilePoints)
    pile.closeSubpath()

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0x10204E, 0.35))
    context.addPath(pile)
    context.setFillColor(color(0xFFFFFF))
    context.fillPath()
    context.restoreGState()

    // A cool shade along the underside gives the pile some depth.
    context.saveGState()
    context.addPath(pile)
    context.clip()
    let shade = CGGradient(
        colorsSpace: space,
        colors: [color(0xB9D2F2, 0), color(0xB9D2F2, 0.85)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        shade, start: CGPoint(x: 512, y: top + 30), end: CGPoint(x: 512, y: top - 26), options: []
    )
    context.restoreGState()

    // The drift along the ground, in front of the window.
    let drift = smoothPath(through: [
        CGPoint(x: 60, y: 236), CGPoint(x: 250, y: 286), CGPoint(x: 430, y: 226),
        CGPoint(x: 620, y: 262), CGPoint(x: 800, y: 222), CGPoint(x: 964, y: 276),
    ])
    drift.addLine(to: CGPoint(x: 964, y: 60))
    drift.addLine(to: CGPoint(x: 60, y: 60))
    drift.closeSubpath()
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: color(0x10204E, 0.3))
    context.addPath(drift)
    context.setFillColor(color(0xFFFFFF))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(drift)
    context.clip()
    let driftShade = CGGradient(
        colorsSpace: space,
        colors: [color(0xFFFFFF, 0), color(0xA9C6EE, 0.9)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        driftShade, start: CGPoint(x: 512, y: 270), end: CGPoint(x: 512, y: 90), options: []
    )
    context.restoreGState()

    // The snowflake: six arms, each with two pairs of barbs.
    let center = CGPoint(x: 512, y: 706)
    let arm: CGFloat = 156
    let flake = CGMutablePath()
    for index in 0..<6 {
        let angle = CGFloat(index) * .pi / 3 + .pi / 2
        let direction = CGPoint(x: cos(angle), y: sin(angle))
        flake.move(to: center)
        flake.addLine(to: CGPoint(x: center.x + direction.x * arm, y: center.y + direction.y * arm))
        for (along, length) in [(0.46, 0.3), (0.74, 0.2)] {
            let joint = CGPoint(
                x: center.x + direction.x * arm * CGFloat(along),
                y: center.y + direction.y * arm * CGFloat(along)
            )
            for side in [-1.0, 1.0] {
                let barb = angle + CGFloat(side) * .pi / 3.4
                flake.move(to: joint)
                flake.addLine(to: CGPoint(
                    x: joint.x + cos(barb) * arm * CGFloat(length),
                    y: joint.y + sin(barb) * arm * CGFloat(length)
                ))
            }
        }
    }
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: color(0x0A1440, 0.5))
    context.addPath(flake)
    context.setStrokeColor(color(0xFFFFFF))
    context.setLineWidth(26)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.strokePath()
    context.restoreGState()

    context.restoreGState()

    // A hairline of light along the top edge, as the system's own icons have.
    context.saveGState()
    context.addPath(shape)
    context.clip()
    context.addPath(CGPath(
        roundedRect: body.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil
    ))
    context.setStrokeColor(color(0xFFFFFF, 0.16))
    context.setLineWidth(4)
    context.strokePath()
    context.restoreGState()

    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        FileHandle.standardError.write(Data("could not write \(url.path)\n".utf8))
        exit(1)
    }
}

func scaled(_ image: CGImage, to size: Int) -> CGImage {
    let context = makeContext(size)
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return context.makeImage()!
}

let master = drawMaster()
if let preview { writePNG(master, to: preview) }

// The sizes macOS asks for, each at normal and double resolution.
let iconset = FileManager.default.temporaryDirectory
    .appendingPathComponent("Snowdrift-\(ProcessInfo.processInfo.processIdentifier).iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    writePNG(scaled(master, to: points), to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    writePNG(scaled(master, to: points * 2), to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write(Data("iconutil failed\n".utf8))
    exit(1)
}
print("Wrote \(output.path)")
