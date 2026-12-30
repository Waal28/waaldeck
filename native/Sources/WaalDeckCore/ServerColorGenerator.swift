import Foundation

/// Pure-Foundation generator and resolver for card accent colors (named presets + `#RRGGBB` hex).
public enum ServerColorGenerator {
    public struct RGBComponents: Equatable, Sendable {
        public let red: Double
        public let green: Double
        public let blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    private static let legacyNamedHexes: [String: String] = [
        "emerald": "#34D399",
        "sky": "#38BDF8",
        "violet": "#A78BFA",
        "amber": "#FBBF24",
        "rose": "#FB7185",
        "cyan": "#22D3EE",
        "indigo": "#818CF8",
        "zinc": "#A1A1AA"
    ]

    public static func canonicalHex(for value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let lower = raw.lowercased()
        if let mapped = legacyNamedHexes[lower] {
            return mapped
        }
        let stripped = lower.hasPrefix("#") ? String(lower.dropFirst()) : lower
        guard stripped.count == 6, UInt32(stripped, radix: 16) != nil else {
            return nil
        }
        return "#\(stripped.uppercased())"
    }

    public static func rgbComponents(for value: String?) -> RGBComponents? {
        guard let hex = canonicalHex(for: value) else { return nil }
        let hexDigits = String(hex.dropFirst())
        guard let rgb = UInt32(hexDigits, radix: 16) else { return nil }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return RGBComponents(red: r, green: g, blue: b)
    }

    public static func isColorUsed(_ candidate: String?, in existingColors: [String]) -> Bool {
        guard let targetHex = canonicalHex(for: candidate) else { return false }
        for existing in existingColors {
            if canonicalHex(for: existing) == targetHex {
                return true
            }
        }
        return false
    }

    /// Generates a bright, dark-theme-friendly `#RRGGBB` hex color unused by any entry in `existingColors`.
    public static func generateUniqueHexColor(excluding existingColors: [String]) -> String {
        var usedHexes = Set<String>()
        var usedRGBs: [RGBComponents] = []
        for entry in existingColors {
            if let hex = canonicalHex(for: entry), usedHexes.insert(hex).inserted,
               let rgb = rgbComponents(for: hex) {
                usedRGBs.append(rgb)
            }
        }

        var bestCandidate: String?
        var bestMinDistance = -1.0
        let distinctDistanceThreshold = 0.24

        for _ in 0..<64 {
            let hue = Double.random(in: 0..<360)
            let sat = Double.random(in: 0.65...0.92)
            let light = Double.random(in: 0.56...0.72)
            let candidate = hslToHex(hueDegrees: hue, saturation: sat, lightness: light)
            guard !usedHexes.contains(candidate), let rgb = rgbComponents(for: candidate) else {
                continue
            }

            if usedRGBs.isEmpty {
                return candidate
            }

            let minDistance = usedRGBs.map { distanceSquared(rgb, $0) }.min() ?? 1.0
            if minDistance >= distinctDistanceThreshold * distinctDistanceThreshold {
                return candidate
            }
            if minDistance > bestMinDistance {
                bestMinDistance = minDistance
                bestCandidate = candidate
            }
        }

        if let bestCandidate {
            return bestCandidate
        }

        // Deterministic fallback scan if random pool somehow collided completely.
        for step in 0..<360 {
            let hue = Double(step)
            for light in [0.62, 0.54, 0.70, 0.48] {
                let candidate = hslToHex(hueDegrees: hue, saturation: 0.78, lightness: light)
                if !usedHexes.contains(candidate) {
                    return candidate
                }
            }
        }
        return "#34D399"
    }

    private static func distanceSquared(_ a: RGBComponents, _ b: RGBComponents) -> Double {
        let dr = a.red - b.red
        let dg = a.green - b.green
        let db = a.blue - b.blue
        return dr * dr + dg * dg + db * db
    }

    private static func hslToHex(hueDegrees: Double, saturation: Double, lightness: Double) -> String {
        let h = ((hueDegrees.truncatingRemainder(dividingBy: 360.0)) + 360.0)
            .truncatingRemainder(dividingBy: 360.0) / 360.0
        let c = (1.0 - abs(2.0 * lightness - 1.0)) * saturation
        let x = c * (1.0 - abs((h * 6.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = lightness - c / 2.0

        let (r1, g1, b1): (Double, Double, Double)
        switch h * 6.0 {
        case 0..<1: (r1, g1, b1) = (c, x, 0)
        case 1..<2: (r1, g1, b1) = (x, c, 0)
        case 2..<3: (r1, g1, b1) = (0, c, x)
        case 3..<4: (r1, g1, b1) = (0, x, c)
        case 4..<5: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }

        let r = max(0, min(255, Int(((r1 + m) * 255.0).rounded())))
        let g = max(0, min(255, Int(((g1 + m) * 255.0).rounded())))
        let b = max(0, min(255, Int(((b1 + m) * 255.0).rounded())))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
