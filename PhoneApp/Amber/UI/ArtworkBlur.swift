import AmberAudioCore
import CryptoKit
import ImageIO
import UIKit

enum ArtworkData {
  static func load(_ url: URL) async throws -> Data {
    if url.isFileURL {
      let local = url.artworkAt(1200)
      return try await Task.detached(priority: .utility) { try Data(contentsOf: local) }.value
    }
    let (data, response) = try await URLSession.shared.data(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    return data
  }
}

@MainActor
final class ArtworkImageStore {
  static let shared = ArtworkImageStore()
  private struct Key: Hashable, Sendable {
    let url: URL
    let pixels: Int
    var cacheKey: NSString { "\(pixels):\(url.absoluteString)" as NSString }
  }
  private let renditions = NSCache<NSString, UIImage>()
  private let previews = NSCache<NSURL, UIImage>()
  private struct Request {
    let id: UUID
    let task: Task<UIImage?, Never>
    var consumers: Set<UUID>
  }
  private var pending: [Key: Request] = [:]

  init() {
    renditions.totalCostLimit = 32 * 1024 * 1024
    previews.totalCostLimit = 32 * 1024 * 1024
    renditions.countLimit = 96
    previews.countLimit = 64
  }

  func cached(for source: URL, pixels: Int) -> UIImage? {
    renditions.object(forKey: Key(url: source.artworkAt(pixels), pixels: pixels).cacheKey)
      ?? previews.object(forKey: source.artworkAt(1200) as NSURL)
  }

  func image(
    for source: URL, pixels: Int,
    load: @escaping @Sendable (URL) async throws -> Data = { try await ArtworkData.load($0) }
  ) async -> UIImage? {
    guard !Task.isCancelled else { return nil }
    let requested = source.artworkAt(pixels)
    let key = Key(url: requested, pixels: pixels)
    if let exact = renditions.object(forKey: key.cacheKey) { return exact }
    let preview = previews.object(forKey: source.artworkAt(1200) as NSURL)
    let consumer = UUID()
    let request: Request
    if var existing = pending[key] {
      existing.consumers.insert(consumer)
      pending[key] = existing
      request = existing
    } else {
      let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
        if let preview, min(preview.size.width, preview.size.height) * preview.scale >= CGFloat(pixels) {
          let scale = CGFloat(pixels) / (max(preview.size.width, preview.size.height) * preview.scale)
          if let image = await preview.byPreparingThumbnail(ofSize: CGSize(
            width: preview.size.width * preview.scale * scale,
            height: preview.size.height * preview.scale * scale)) { return image }
        }
        for url in requested == source ? [source] : [requested, source] {
          guard !Task.isCancelled else { return nil }
          guard let data = try? await load(url), !Task.isCancelled else { continue }
          if let image = Self.downsample(data, pixels: pixels) { return image }
        }
        return nil
      }
      request = Request(id: UUID(), task: task, consumers: [consumer])
      pending[key] = request
    }
    let image = await withTaskCancellationHandler {
      await request.task.value
    } onCancel: {
      Task { @MainActor [weak self] in
        self?.release(consumer, request: request.id, url: key)
      }
    }
    defer { release(consumer, request: request.id, url: key) }
    guard !Task.isCancelled else { return nil }
    if let image {
      let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
      renditions.setObject(image, forKey: key.cacheKey, cost: cost)
      let previewKey = source.artworkAt(1200) as NSURL
      let previous = previews.object(forKey: previewKey)
      let previousArea = previous.map { $0.size.width * $0.size.height * $0.scale * $0.scale } ?? 0
      let area = image.size.width * image.size.height * image.scale * image.scale
      if area >= previousArea { previews.setObject(image, forKey: previewKey, cost: cost) }
    }
    return image
  }

  private func release(_ consumer: UUID, request id: UUID, url: Key) {
    guard var request = pending[url], request.id == id else { return }
    request.consumers.remove(consumer)
    if request.consumers.isEmpty {
      request.task.cancel()
      pending[url] = nil
    } else { pending[url] = request }
  }

  nonisolated static func downsample(_ data: Data, pixels: Int) -> UIImage? {
    autoreleasepool {
      guard let source = CGImageSourceCreateWithData(data as CFData,
        [kCGImageSourceShouldCache: false] as CFDictionary),
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceShouldCacheImmediately: true,
          kCGImageSourceThumbnailMaxPixelSize: max(1, pixels),
        ] as CFDictionary) else { return nil }
      return UIImage(cgImage: image)
    }
  }
}

enum OfflineArtworkCache {
  static func copy(
    _ url: URL, folder: URL? = nil,
    load: @Sendable (URL) async throws -> Data = { source in
      if source.isFileURL { return try await ArtworkData.load(source) }
      var request = URLRequest(url: source)
      request.timeoutInterval = 8
      let (data, response) = try await URLSession.shared.data(for: request)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else {
        throw URLError(.badServerResponse)
      }
      return data
    }
  ) async -> URL? {
    guard url.isFileURL || ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
      return nil
    }
    let destination =
      folder
      ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("LocalArtwork", isDirectory: true)
    let key = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }
      .joined()
    let target = destination.appendingPathComponent("download-" + key + ".image")
    if await Task.detached(
      priority: .utility,
      operation: {
        guard let data = try? Data(contentsOf: target) else { return false }
        return UIImage(data: data) != nil
      }
    ).value {
      return target
    }
    let enlarged = url.artworkAt(1200)
    for source in enlarged == url ? [url] : [enlarged, url] {
      do {
        try Task.checkCancellation()
        let data = try await load(source)
        try Task.checkCancellation()
        return try await Task.detached(priority: .utility) {
          guard UIImage(data: data) != nil else { throw URLError(.cannotDecodeContentData) }
          try FileManager.default.createDirectory(
            at: destination, withIntermediateDirectories: true)
          try data.write(to: target, options: .atomic)
          return target
        }.value
      } catch is CancellationError { return nil } catch { continue }
    }
    return nil
  }
}


enum ArtworkBlur {
  static func render(_ image: UIImage) -> UIImage? {
    guard let source = image.cgImage else { return nil }
    let scale = min(1, 128 / CGFloat(max(source.width, source.height)))
    let width = max(1, Int((CGFloat(source.width) * scale).rounded()))
    let height = max(1, Int((CGFloat(source.height) * scale).rounded()))
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height,
          bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.interpolationQuality = .high
      context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return nil }
    let pixels = KotlinIntArray(size: Int32(width * height))
    for index in 0..<(width * height) {
      let offset = index * 4
      let color =
        UInt32(0xff00_0000) | UInt32(bytes[offset]) << 16
        | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2])
      pixels.set(index: Int32(index), value: Int32(bitPattern: color))
    }
    let blurred = AndroidArtworkBlurKt.fullArtworkBlur(
      pixels: pixels, width: Int32(width), height: Int32(height))
    for index in 0..<(width * height) {
      let color = UInt32(bitPattern: blurred.get(index: Int32(index)))
      bytes[index * 4] = UInt8((color >> 16) & 255)
      bytes[index * 4 + 1] = UInt8((color >> 8) & 255)
      bytes[index * 4 + 2] = UInt8(color & 255)
      bytes[index * 4 + 3] = 255
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
      let result = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { return nil }
    return UIImage(cgImage: result)
  }
}



struct ArtworkPaletteColors: Sendable {
  let background: Int32
  let wash: Int32
  let accent: Int32
}

actor ArtworkPaletteStore {
  static let shared = ArtworkPaletteStore()
  private var cached: [URL: ArtworkPaletteColors] = [:]
  private var pending: [URL: Task<ArtworkPaletteColors?, Never>] = [:]

  func colors(for url: URL) async -> ArtworkPaletteColors? {
    if let colors = cached[url] { return colors }
    if let task = pending[url] { return await task.value }
    let task = Task { () -> ArtworkPaletteColors? in
      let data: Data
      if url.isFileURL {
        guard let file = try? await ArtworkData.load(url) else { return nil }
        data = file
      } else {
        guard let (bytes, response) = try? await URLSession.shared.data(from: url),
          (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        data = bytes
      }
      return Self.extract(data)
    }
    pending[url] = task
    let colors = await task.value
    pending[url] = nil
    if let colors {
      if cached.count >= 64 { cached.removeAll(keepingCapacity: true) }
      cached[url] = colors
    }
    return colors
  }

  nonisolated static func extract(_ data: Data) -> ArtworkPaletteColors? {
    guard let image = UIImage(data: data), let pixels = image.palettePixels() else { return nil }
    let palette = PaletteQuantizerKt.artworkPalette(pixels: pixels, width: 128, height: 128)
    return ArtworkPaletteColors(
      background: palette.get(index: 0), wash: palette.get(index: 1), accent: palette.get(index: 2))
  }
}

extension UIImage {
  func palettePixels() -> KotlinIntArray? {
    guard let cgImage else { return nil }
    var bytes = [UInt8](repeating: 0, count: 128 * 128 * 4)
    let success = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: 128, height: 128,
          bitsPerComponent: 8, bytesPerRow: 512, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.interpolationQuality = .none
      context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 128, height: 128))
      return true
    }
    guard success else { return nil }
    let pixels = KotlinIntArray(size: 128 * 128)
    for index in 0..<(128 * 128) {
      let offset = index * 4
      let value =
        UInt32(0xff00_0000) | UInt32(bytes[offset]) << 16 | UInt32(bytes[offset + 1]) << 8
        | UInt32(bytes[offset + 2])
      pixels.set(index: Int32(index), value: Int32(bitPattern: value))
    }
    return pixels
  }
}
