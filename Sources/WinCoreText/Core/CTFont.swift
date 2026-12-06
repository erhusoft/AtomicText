import Foundation
import WinCoreGraphics

public struct CTFont: Sendable, Equatable, Hashable {
    public let name: String
    public let size: Double
    public let weight: Double
    
    public init(name: String = "Segoe UI Variable", size: Double = 16.0, weight: Double = 400.0) {
        self.name = name
        self.size = size
        self.weight = weight
    }

    public static func system(size: Double, weight: Double = 400.0) -> CTFont {
        #if canImport(Darwin)
        CTFont(name: "SF Pro", size: size, weight: weight)
        #else
        CTFont(name: "Segoe UI Variable Display", size: size, weight: weight)
        #endif
    }

    public var ascent: Double { size * 0.8 }
    public var descent: Double { size * 0.2 }
    public var leading: Double { size * 0.1 }
    public var lineHeight: Double { ascent + descent + leading }
}

public func CTFontCreate(name: String, size: Double) -> CTFont {
    CTFont(name: name, size: size)
}

public struct CTRun: Sendable {
    public let glyphCount: Int
    public let font: CTFont

    public init(glyphCount: Int, font: CTFont) {
        self.glyphCount = glyphCount
        self.font = font
    }
}
