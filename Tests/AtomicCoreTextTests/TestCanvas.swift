// A picture to draw text in, whose pixels the tests can read: a bitmap context of CoreGraphics on the Mac, and on Windows
// the context of AtomicGraphics, whose recorded paths Direct2D paints into a bitmap. `ATOMIC_CORETEXT_SHOTS` names a
// folder where the pictures are saved as PNG.
#if os(Windows)
import AtomicCoreText
import AtomicGraphics
import CDirect2DCanvas
import WinSDK
import class Foundation.ProcessInfo

typealias AtomicCoreTextFloat = AtomicGraphics.CGFloat
typealias AtomicCoreTextPoint = AtomicGraphics.CGPoint

enum AtomicCoreTextColor {
    static func make(red: Double, green: Double, blue: Double) -> CGColor { CGColor(red: red, green: green, blue: blue) }
}
#else
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

typealias AtomicCoreTextFloat = CGFloat
typealias AtomicCoreTextPoint = CGPoint

enum AtomicCoreTextColor {
    static func make(red: Double, green: Double, blue: Double) -> CGColor { CGColor(red: red, green: green, blue: blue, alpha: 1) }
}
#endif

struct InkBounds {
    var minX: Double, minY: Double, maxX: Double, maxY: Double
}

struct InkColor {
    var red: Double, green: Double, blue: Double
}

final class TestCanvas {
    let width: Int, height: Int
    let background: (Double, Double, Double)?
    let context: CGContext

    init(width: Int, height: Int, background: (Double, Double, Double)? = nil) {
        self.width = width
        self.height = height
        self.background = background
        #if os(Windows)
        context = CGContext(bounds: AtomicGraphics.CGRect(x: 0, y: 0, width: Double(width), height: Double(height)))
        #else
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if let (r, g, b) = background {
            context.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        #endif
    }

    /// Makes y go down from the top, as in a flipped view.
    func flip() {
        #if os(Windows)
        context.transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: Double(height))
        #else
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        #endif
    }

    /// Red, green, blue and alpha of each pixel, not premultiplied, from the top row down.
    func pixels() -> [UInt8] {
        #if os(Windows)
        var bgra = [UInt8](repeating: 0, count: width * height * 4)
        guard let canvas = D2DCanvasCreate() else { return bgra }
        defer { D2DCanvasDestroy(canvas) }
        guard D2DCanvasBeginBitmap(canvas, UInt32(width), UInt32(height), 1) else { return bgra }
        func paint(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> D2DCanvasPaint {
            var paint = D2DCanvasPaint()
            paint.kind = 0
            paint.color = (r, g, b, a)
            return paint
        }
        if let (r, g, b) = background {
            var fill = paint(r, g, b, 1)
            D2DCanvasFillRect(canvas, 0, 0, Double(width), Double(height), &fill)
        }
        let h = Double(height)
        for command in context.drawingCommands {
            guard case let .fillPath(path, color, alpha) = command else { continue }
            var verbs: [UInt8] = []
            var points: [Double] = []
            for element in path.elements {
                switch element {
                case let .moveToPoint(p): verbs.append(0); points += [p.x, h - p.y]
                case let .addLineToPoint(p): verbs.append(1); points += [p.x, h - p.y]
                case let .addQuadCurveToPoint(c, p): verbs.append(2); points += [c.x, h - c.y, p.x, h - p.y]
                case let .addCurveToPoint(c1, c2, p): verbs.append(3); points += [c1.x, h - c1.y, c2.x, h - c2.y, p.x, h - p.y]
                case .closeSubpath: verbs.append(4)
                }
            }
            var fill = paint(color.red, color.green, color.blue, color.alpha * alpha)
            verbs.withUnsafeBufferPointer { verbs in
                points.withUnsafeBufferPointer { points in
                    var shape = D2DCanvasPath(verbs: verbs.baseAddress, count: verbs.count, points: points.baseAddress, isEvenOdd: false)
                    D2DCanvasFill(canvas, &shape, &fill)
                }
            }
        }
        _ = D2DCanvasEndBitmap(canvas, &bgra)
        var rgba = bgra
        for i in stride(from: 0, to: rgba.count, by: 4) {
            let a = Double(bgra[i + 3])
            func straight(_ value: UInt8) -> UInt8 { a > 0 ? UInt8(min(255, (Double(value) * 255 / a).rounded())) : 0 }
            (rgba[i], rgba[i + 1], rgba[i + 2]) = (straight(bgra[i + 2]), straight(bgra[i + 1]), straight(bgra[i]))
        }
        return rgba
        #else
        guard let data = context.data else { return [] }
        let premultiplied = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
        var rgba = premultiplied
        for i in stride(from: 0, to: rgba.count, by: 4) {
            let a = Double(premultiplied[i + 3])
            for c in 0..<3 { rgba[i + c] = a > 0 ? UInt8(min(255, (Double(premultiplied[i + c]) * 255 / a).rounded())) : 0 }
        }
        return rgba
        #endif
    }

    private func isInk(_ pixels: [UInt8], _ i: Int) -> Bool {
        guard let (r, g, b) = background else { return pixels[i + 3] > 8 }
        let distance = abs(Double(pixels[i]) - r * 255) + abs(Double(pixels[i + 1]) - g * 255) + abs(Double(pixels[i + 2]) - b * 255)
        return distance > 24
    }

    /// The box of the pixels that were painted, y up from the bottom of the picture.
    func inkBounds() -> InkBounds? {
        let pixels = pixels()
        var found: InkBounds?
        for row in 0..<height {
            for column in 0..<width where isInk(pixels, (row * width + column) * 4) {
                let (x, y) = (Double(column), Double(height - row - 1))
                if var box = found {
                    box.minX = min(box.minX, x); box.maxX = max(box.maxX, x + 1)
                    box.minY = min(box.minY, y); box.maxY = max(box.maxY, y + 1)
                    found = box
                } else {
                    found = InkBounds(minX: x, minY: y, maxX: x + 1, maxY: y + 1)
                }
            }
        }
        return found
    }

    /// The colors of the pixels that were painted in full, from a column to the right.
    func inkColors(fromColumn first: Int = 0) -> [InkColor] {
        let pixels = pixels()
        var colors: [InkColor] = []
        for i in stride(from: 0, to: pixels.count, by: 4) where (i / 4) % width >= first && pixels[i + 3] > 240 && isInk(pixels, i) {
            colors.append(InkColor(red: Double(pixels[i]) / 255, green: Double(pixels[i + 1]) / 255, blue: Double(pixels[i + 2]) / 255))
        }
        return colors
    }

    /// Saves the picture as `<name>.png` in the folder that `ATOMIC_CORETEXT_SHOTS` names, if it names one.
    func save(as name: String) throws {
        #if os(Windows)
        guard let folder = ProcessInfo.processInfo.environment["ATOMIC_CORETEXT_SHOTS"], !folder.isEmpty else { return }
        let png = PNG.encode(rgba: pixels(), width: width, height: height)
        let path = folder + "\\" + name + ".png"
        let file = path.withCString(encodedAs: UTF16.self) {
            CreateFileW($0, DWORD(GENERIC_WRITE), 0, nil, DWORD(CREATE_ALWAYS), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
        }
        guard let file, file != INVALID_HANDLE_VALUE else { return }
        defer { CloseHandle(file) }
        var written: DWORD = 0
        _ = png.withUnsafeBytes { WriteFile(file, $0.baseAddress, DWORD($0.count), &written, nil) }
        #else
        guard let folder = ProcessInfo.processInfo.environment["ATOMIC_CORETEXT_SHOTS"], !folder.isEmpty,
              let image = context.makeImage() else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        #endif
    }
}

#if os(Windows)
/// PNG files with the pixels stored, not compressed.
enum PNG {
    static func encode(rgba: [UInt8], width: Int, height: Int) -> [UInt8] {
        var raw: [UInt8] = []
        raw.reserveCapacity((width * 4 + 1) * height)
        for row in 0..<height {
            raw.append(0)
            raw += rgba[(row * width * 4)..<((row + 1) * width * 4)]
        }
        var zlib: [UInt8] = [0x78, 0x01]
        var offset = 0
        repeat {
            let count = min(65535, raw.count - offset)
            let isLast = offset + count == raw.count
            zlib.append(isLast ? 1 : 0)
            zlib += [UInt8(count & 0xFF), UInt8(count >> 8), UInt8(~count & 0xFF), UInt8((~count >> 8) & 0xFF)]
            zlib += raw[offset..<(offset + count)]
            offset += count
        } while offset < raw.count
        var (a, b): (UInt32, UInt32) = (1, 0)
        for byte in raw { a = (a + UInt32(byte)) % 65521; b = (b + a) % 65521 }
        zlib += bigEndian((b << 16) | a)

        var file: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        file += chunk("IHDR", bigEndian(UInt32(width)) + bigEndian(UInt32(height)) + [8, 6, 0, 0, 0])
        file += chunk("IDAT", zlib)
        file += chunk("IEND", [])
        return file
    }

    static func bigEndian(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    static func chunk(_ type: String, _ data: [UInt8]) -> [UInt8] {
        let body = Array(type.utf8) + data
        return bigEndian(UInt32(data.count)) + body + bigEndian(crc(body))
    }

    static func crc(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 != 0 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
        }
        return ~crc
    }
}
#endif
