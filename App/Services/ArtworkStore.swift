import ImageIO
import SwiftUI
import UIKit

/// Loads covers, keeps them in memory, and draws one for items that have none.
@MainActor
final class ArtworkStore {
    static let shared = ArtworkStore()
    private let images = NSCache<NSString, UIImage>()
    private var palettes: [String: Palette] = [:]

    func image(_ artwork: Artwork) async -> UIImage? {
        let key = Self.key(artwork)
        if let known = images.object(forKey: key as NSString) { return known }
        let data: Data?
        switch artwork {
        case .stored(let name): data = try? Data(contentsOf: Folders.artwork.appending(path: name))
        case .remote(let url): data = try? await Web.data(from: url)
        }
        guard let data, let image = await Task.detached(operation: { Self.shrink(data, to: 900) }).value else { return nil }
        images.setObject(image, forKey: key as NSString)
        return image
    }

    func cached(_ artwork: Artwork?) -> UIImage? { artwork.flatMap { images.object(forKey: Self.key($0) as NSString) } }

    /// The cover of an item, drawn if it has none. For places that need a real picture.
    func image(for item: MediaItem) async -> UIImage {
        if let artwork = item.artwork, let image = await self.image(artwork) { return image }
        let renderer = ImageRenderer(content: DrawnCover(seed: item.collection.isEmpty ? item.title : item.collection).frame(width: 300, height: 300))
        renderer.scale = 2
        return renderer.uiImage ?? UIImage()
    }

    func palette(for item: MediaItem) async -> Palette {
        let key = item.artwork.map(Self.key) ?? item.id
        if let known = palettes[key] { return known }
        guard let artwork = item.artwork, let image = await self.image(artwork), let palette = Palette(of: image) else {
            return Palette(seed: item.collection.isEmpty ? item.title : item.collection)
        }
        palettes[key] = palette
        return palette
    }

    private static func key(_ artwork: Artwork) -> String {
        switch artwork {
        case .stored(let name): name
        case .remote(let url): url.absoluteString
        }
    }

    nonisolated static func shrink(_ data: Data, to side: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

/// Three colors that stand for a cover, used for the backgrounds behind the glass.
struct Palette: Equatable {
    var colors: [Color]

    init(colors: [Color]) { self.colors = colors }

    init(seed: String) {
        // Swift's own hash changes on every launch.
        let number = seed.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) ^ $1.value }
        let hue = Double(number % 360) / 360
        func shifted(_ by: Double) -> Double { (hue + by).truncatingRemainder(dividingBy: 1) }
        colors = [Color(hue: hue, saturation: 0.72, brightness: 0.86), Color(hue: shifted(0.09), saturation: 0.8, brightness: 0.62),
                  Color(hue: shifted(0.92), saturation: 0.62, brightness: 0.42)]
    }

    init?(of image: UIImage) {
        let side = 14
        guard let cgImage = image.cgImage,
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let memory = context.data else { return nil }
        let pixels = UnsafeRawBufferPointer(start: memory, count: side * side * 4)

        struct Tone { var hue, saturation, brightness: CGFloat }
        var tones: [Tone] = []
        for index in stride(from: 0, to: pixels.count, by: 4) {
            var tone = Tone(hue: 0, saturation: 0, brightness: 0)
            UIColor(red: CGFloat(pixels[index]) / 255, green: CGFloat(pixels[index + 1]) / 255, blue: CGFloat(pixels[index + 2]) / 255, alpha: 1)
                .getHue(&tone.hue, saturation: &tone.saturation, brightness: &tone.brightness, alpha: nil)
            tones.append(tone)
        }
        func strength(_ tone: Tone) -> CGFloat { tone.saturation * tone.brightness }
        func distance(_ a: Tone, _ b: Tone) -> CGFloat { min(abs(a.hue - b.hue), 1 - abs(a.hue - b.hue)) }
        guard let main = tones.max(by: { strength($0) < strength($1) }),
              let other = tones.max(by: { distance($0, main) * strength($0) < distance($1, main) * strength($1) }),
              let dark = tones.min(by: { $0.brightness < $1.brightness }) else { return nil }
        func color(_ tone: Tone, _ low: CGFloat, _ high: CGFloat) -> Color {
            Color(hue: tone.hue, saturation: min(tone.saturation, 0.85), brightness: min(max(tone.brightness, low), high))
        }
        colors = [color(main, 0.5, 0.88), color(other, 0.35, 0.7), color(dark, 0.14, 0.4)]
    }
}
