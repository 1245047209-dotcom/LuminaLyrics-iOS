import UIKit

enum ColorExtractor {
    static func extractPalette(from image: UIImage) -> AppPalette {
        guard let cgImage = image.cgImage else { return .defaultPalette }

        let size = 24
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * size * 4)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &pixels,
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return .defaultPalette
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var candidates: [(color: RGBColor, score: Double)] = []
        var avgR = 0.0, avgG = 0.0, avgB = 0.0, count = 0.0

        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0

            avgR += r; avgG += g; avgB += b; count += 1

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let luma = 0.299 * r + 0.587 * g + 0.114 * b
            let sat = maxC > 0.01 ? (maxC - minC) / maxC : 0

            if luma > 0.12 && luma < 0.88 {
                let score = sat * 2.4 + (1.0 - abs(luma - 0.52)) * 0.8
                candidates.append((RGBColor(r: r, g: g, b: b), score))
            }
        }

        guard !candidates.isEmpty else {
            if count > 0 {
                let base = RGBColor(
                    r: min(0.65, max(0.12, avgR / count)),
                    g: min(0.65, max(0.12, avgG / count)),
                    b: min(0.65, max(0.12, avgB / count))
                )
                return AppPalette(primary: base, secondary: .init(r: base.r * 0.55, g: base.g * 0.55, b: base.b * 0.7), accent: AppPalette.defaultPalette.accent)
            }
            return .defaultPalette
        }

        candidates.sort { $0.score > $1.score }
        let primary = candidates[0].color

        let secondary = candidates.first { c in
            let dist = abs(c.color.r - primary.r) + abs(c.color.g - primary.g) + abs(c.color.b - primary.b)
            return dist > 0.35
        }?.color ?? RGBColor(
            r: max(0.06, primary.r * 0.55),
            g: max(0.08, primary.g * 0.65),
            b: min(0.9, primary.b * 0.85 + 0.15)
        )

        let accent = RGBColor(
            r: min(1.0, primary.r * 0.65 + 0.35),
            g: min(1.0, primary.g * 0.65 + 0.38),
            b: min(1.0, primary.b * 0.65 + 0.32)
        )

        return AppPalette(
            primary: RGBColor(r: primary.r * 0.85, g: primary.g * 0.85, b: primary.b * 0.85),
            secondary: RGBColor(r: secondary.r * 0.72, g: secondary.g * 0.72, b: secondary.b * 0.72),
            accent: accent
        )
    }
}
