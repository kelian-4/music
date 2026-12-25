import AmberAudioCore
import SwiftUI

struct Backdrop: View {
  @Environment(AppModel.self) private var app
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let url: URL?
  var canvasFrame: UIImage? = nil
  var preferCanvas = false
  var extendsIntoSafeArea = true
  var fullArtwork = true
  var seamFraction: CGFloat = 0
  var replayCard = false
  var isActive = true
  var audioLevel: (() -> PlaybackBackdropAudioLevel)? = nil
  var onCoverPaletteReady: ((Bool) -> Void)? = nil
  var onControlColors: ((PlayerControlColors?) -> Void)? = nil
  @State private var cover: UIImage?
  @State private var palette: PlayerBackdropPalette?
  @State private var canvasPalette: PlayerBackdropPalette?
  @State private var mesh: UIImage?
  @State private var incomingMesh: UIImage?
  @State private var meshFade = 0.0
  @State private var meshGeneration = 0

  var body: some View {
    GeometryReader { geometry in
      ZStack {
        Color(white: 18 / 255)
        if fullArtwork {
          let useCanvas = canvasFrame != nil && (preferCanvas || palette == nil)
          if let colors = useCanvas ? canvasPalette ?? palette : palette {
            PlayerColorField(palette: colors,
              moving: isActive && scenePhase == .active
                && !app.settings.reduceAnimation && !reduceMotion,
              audioLevel: audioLevel)
          }
        } else {
          ZStack {
            if let mesh { meshLayer(mesh, size: geometry.size) }
            if let incomingMesh { meshLayer(incomingMesh, size: geometry.size).opacity(meshFade) }
          }.blur(radius: replayCard ? 34 : (app.settings.reduceBlur ? 0 : 32), opaque: true)
        }
        if !fullArtwork {
          LinearGradient(
          stops: replayCard
            ? [
              .init(color: .black.opacity(0.18), location: 0),
              .init(color: .black.opacity(0.30), location: 0.55),
              .init(color: .black.opacity(0.55), location: 1),
            ]
            : [
                .init(color: .black.opacity(0.06), location: 0),
                .init(color: .black.opacity(0.30), location: 1),
              ], startPoint: .top, endPoint: .bottom)
        }
      }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
    }.ignoresSafeArea(.container, edges: extendsIntoSafeArea ? .all : [])
      .task(id: url) {
        onCoverPaletteReady?(false)
        onControlColors?(nil)
        guard let url else {
          cover = nil
          palette = nil
          mesh = nil
          return
        }
        do {
          let loaded: UIImage?
          if fullArtwork {
            loaded = await ArtworkImageStore.shared.image(for: url, pixels: 160)
          } else {
            loaded = UIImage(data: try await ArtworkData.load(url))
          }
          try Task.checkCancellation()
          guard let image = loaded else { return }
          cover = image
          if fullArtwork {
            let prepared = await Task.detached(priority: .utility) {
              PlayerBackdropPalette(image)
            }.value
            try Task.checkCancellation()
            withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .easeInOut(duration: 0.8)) {
              palette = prepared
            }
            onCoverPaletteReady?(prepared != nil)
            onControlColors?(prepared?.controlColors)
          } else {
            updateMesh(canvasFrame ?? image)
          }
        } catch {                                                                                  }
      }
      .onChange(of: canvasFrame) { _, frame in
        guard !fullArtwork else { return }
        if let frame { updateMesh(frame) } else if let cover { updateMesh(cover) }
      }
      .task(id: fullArtwork && (preferCanvas || cover == nil) ? canvasFrame : nil) {
        guard let canvasFrame else { canvasPalette = nil; return }
        guard fullArtwork, preferCanvas || cover == nil else { return }
        let prepared = await Task.detached(priority: .utility) {
          PlayerBackdropPalette(canvasFrame)
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .easeInOut(duration: 0.9)) {
          canvasPalette = prepared
          if palette == nil { onControlColors?(prepared?.controlColors) }
        }
      }
      .animation(app.settings.reduceAnimation || reduceMotion ? nil : .easeInOut(duration: 0.4),
        value: preferCanvas)
  }

  private func meshLayer(_ image: UIImage, size: CGSize) -> some View {
    VStack(spacing: 0) {
      if let row = image.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: 32, height: 1)),
        seamFraction > 0
      {
        Image(decorative: row, scale: 1).resizable().frame(height: size.height * seamFraction)
      }
      Image(uiImage: image).resizable()
    }.frame(width: size.width, height: size.height)
  }

  private func updateMesh(_ image: UIImage) {
    guard let cgImage = image.cgImage else { return }
    let scale = min(1, 120 / CGFloat(max(cgImage.width, cgImage.height)))
    let width = max(1, Int((CGFloat(cgImage.width) * scale).rounded()))
    let height = max(1, Int((CGFloat(cgImage.height) * scale).rounded()))
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height,
          bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return }
    let pixels = KotlinIntArray(size: Int32(width * height))
    for index in 0..<(width * height) {
      let offset = index * 4
      let argb =
        UInt32(0xff00_0000) | UInt32(rgba[offset]) << 16
        | UInt32(rgba[offset + 1]) << 8 | UInt32(rgba[offset + 2])
      pixels.set(index: Int32(index), value: Int32(bitPattern: argb))
    }
    let output = ArtworkMeshKt.artworkMesh(
      pixels: pixels, width: Int32(width), height: Int32(height),
      imageUrl: url?.absoluteString ?? "")
    var bytes = [UInt8](repeating: 255, count: 32 * 32 * 4)
    for index in 0..<(32 * 32) {
      let pixel = UInt32(bitPattern: output.get(index: Int32(index)))
      bytes[index * 4] = UInt8((pixel >> 16) & 255)
      bytes[index * 4 + 1] = UInt8((pixel >> 8) & 255)
      bytes[index * 4 + 2] = UInt8(pixel & 255)
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
      let rendered = CGImage(
        width: 32, height: 32, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { return }
    let next = UIImage(cgImage: rendered)
    meshGeneration += 1
    let generation = meshGeneration
    if mesh == nil || app.settings.reduceAnimation {
      mesh = next
      incomingMesh = nil
      return
    }


    if let incomingMesh { mesh = incomingMesh }
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      incomingMesh = next
      meshFade = 0
    }
    Task { @MainActor in
      await Task.yield()
      guard generation == meshGeneration else { return }
      withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.9)) { meshFade = 1 }
      do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
      guard generation == meshGeneration else { return }
      withTransaction(transaction) {
        mesh = next
        incomingMesh = nil
        meshFade = 0
      }
    }
  }
}



struct PlayerControlColors: Equatable, Sendable {
  static let shadeStart = 0.30
  static let shadeEnd = 0.68
  static let shadeOpacity = 0.48
  let artwork: SIMD3<Double>
  let immersive: SIMD3<Double>
  let artworkVisibilityAtCaption: Double

  init(tint: SIMD3<Double>, backgrounds: [SIMD3<Double>], captionHighlight: Double = 1) {
    artwork = PlayerBackdropPalette.readableControlColor(tint: tint, backgrounds: backgrounds)
    immersive = PlayerBackdropPalette.readableControlColor(tint: tint,
      backgrounds: backgrounds.map { $0 * (1 - Self.shadeOpacity) })
    let darkerArtwork = min(1, max(0, (0.73 - captionHighlight) / 0.40))
    artworkVisibilityAtCaption = 0.16 + 0.66 * darkerArtwork
  }
}

struct PlayerBackdropPalette: Equatable, Sendable {
  static let columns = 4
  static let rows = [0.0, 0.22, 0.48, 0.76, 1.0]
  let colors: [SIMD3<Double>]
  let controlColors: PlayerControlColors
  let fallback: UIImage
  private let darkArtwork: Double
  private let accents: [SIMD3<Double>]
  private let accentDepth: Double

  init?(_ image: UIImage) {
    guard let source = image.cgImage else { return nil }
    let side = 24
    var bytes = [UInt8](repeating: 0, count: side * side * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
        bitsPerComponent: 8, bytesPerRow: side * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      context.interpolationQuality = .high
      context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
      return true
    }
    guard drawn else { return nil }
    let pixels = stride(from: 0, to: bytes.count, by: 4).map { offset in
      SIMD3(Double(bytes[offset]), Double(bytes[offset + 1]), Double(bytes[offset + 2])) / 255
    }
    let average = pixels.reduce(SIMD3<Double>.zero, +) / Double(pixels.count)
    let averageLuma = Self.luma(average)
    let chromaSpan = max(average.x, average.y, average.z) - min(average.x, average.y, average.z)
    let lightNeutralArtwork = Self.clamp((averageLuma - 0.62) / 0.20)
      * Self.clamp((0.20 - chromaSpan) / 0.12)
    let darkColor = Self.clamp((0.25 - averageLuma) / 0.12) * Self.clamp((chromaSpan - 0.04) / 0.06)
    darkArtwork = darkColor
    let warmShadows = darkColor * Self.clamp((average.x - max(average.y, average.z)) / 0.07)

    accents = warmShadows < 0.5 ? Self.artworkAccents(pixels) : []
    let accentBalance = accents.count > 1
      ? Self.clamp((0.11 - chromaSpan) / 0.08) : 0
    accentDepth = accents.isEmpty ? 0 : 1 - 0.45 * darkColor
    let localMix = 0.22 + 0.30 * darkColor
    var field: [SIMD3<Double>] = []
    for row in Self.rows.indices {
      for column in 0..<Self.columns {
        var sum = SIMD3<Double>.zero
        var weight = 0.0
        for y in 0..<side {
          for x in 0..<side {
            let dx = (Double(x) + 0.5) / Double(side) - Double(column) / Double(Self.columns - 1)
            let dy = (Double(y) + 0.5) / Double(side) - Self.rows[row]
            let w = exp(-(dx * dx + dy * dy) / 0.32)
            sum += pixels[y * side + x] * w
            weight += w
          }
        }
        let diffuse = average * (1 - localMix) + sum / weight * localMix
        let luminance = Self.luma(diffuse)
        let upper = (0.22 + 0.42 * luminance) * (1 - darkColor)
          + (0.055 + 0.63 * luminance) * darkColor
        let lower = max(0.035 + 0.025 * darkColor, 0.70 * averageLuma * averageLuma)
        let depth = [0, 0.02, 0.15, 0.60, 1][row] - [0, 0.02, 0.10, 0.18, 0][row] * darkColor
          + [0, 0, 0, 0.22, 0][row] * warmShadows


        let shadowLift = 0.037 * warmShadows * (1 - 0.26 * depth)
        let balancedUpper = upper * (1 - accentBalance) + (0.12 + 0.27 * luminance) * accentBalance
        let balancedLower = lower * (1 - accentBalance) + (0.11 + 0.11 * averageLuma) * accentBalance
        let target = balancedUpper * (1 - depth) + balancedLower * depth


        let chroma = diffuse - SIMD3(repeating: luminance)
        let shadowChroma = 1 - 0.40 * warmShadows * Self.rows[row]
        let standard = SIMD3(repeating: target + shadowLift)
          + chroma * (min(1, target / max(0.001, luminance)) * shadowChroma)
        let neutralLevel = 0.49 - 0.175 * pow(Self.rows[row], 1.3)
        let neutral = SIMD3(repeating: neutralLevel) + chroma * 0.25
        let color = standard * (1 - lightNeutralArtwork) + neutral * lightNeutralArtwork
        field.append(SIMD3(Self.clamp(color.x), Self.clamp(color.y), Self.clamp(color.z)))
      }
    }
    colors = field
    let still = Self.coloredField(field, accents: accents, strength: accentDepth, time: 0)
    let lowerLuminance = pixels.suffix(pixels.count / 2).map(Self.luma).sorted()
    let captionHighlight = lowerLuminance[lowerLuminance.count * 4 / 5]
    controlColors = PlayerControlColors(tint: average, backgrounds: Array(still.suffix(Self.columns * 2)),
      captionHighlight: captionHighlight)
    guard let raster = Self.raster(still) else { return nil }
    fallback = raster
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.colors == rhs.colors && lhs.accents == rhs.accents && lhs.accentDepth == rhs.accentDepth
      && lhs.darkArtwork == rhs.darkArtwork
  }
  static func readableControlColor(tint: SIMD3<Double>, backgrounds: [SIMD3<Double>]) -> SIMD3<Double> {
    let white = SIMD3<Double>(repeating: 1)
    let black = SIMD3<Double>.zero
    func luminance(_ color: SIMD3<Double>) -> Double {
      func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
      return luma(SIMD3(linear(color.x), linear(color.y), linear(color.z)))
    }
    let light = backgrounds.map(luminance)
    let base = (light.max() ?? 0) < 0.179 ? white : black
    for tintAmount in [0.24, 0.14, 0.06, 0] {
      let candidate = base * (1 - tintAmount) + tint * tintAmount
      let level = luminance(candidate)
      if light.allSatisfy({ (max($0, level) + 0.05) / (min($0, level) + 0.05) >= 4.5 }) {
        return candidate
      }
    }
    let background = light.reduce(0, +) / Double(max(1, light.count))
    return background < 0.179 ? white : black
  }

  static func luma(_ color: SIMD3<Double>) -> Double {
    color.x * 0.2126 + color.y * 0.7152 + color.z * 0.0722
  }
  private static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }

  private static func artworkAccents(_ pixels: [SIMD3<Double>]) -> [SIMD3<Double>] {
    let count = 24
    var sums = Array(repeating: SIMD3<Double>.zero, count: count)
    var weights = Array(repeating: 0.0, count: count)
    for pixel in pixels {
      let chroma = max(pixel.x, pixel.y, pixel.z) - min(pixel.x, pixel.y, pixel.z)
      guard chroma > 0.10 else { continue }
      let hue = atan2(1.73205 * (pixel.y - pixel.z), 2 * pixel.x - pixel.y - pixel.z)
      let index = Int((hue + .pi) * Double(count) / (2 * .pi)) % count
      let weight = chroma * chroma
      sums[index] += (pixel - SIMD3(repeating: luma(pixel))) * weight
      weights[index] += weight
    }
    let peaks = (0..<count).map { index -> (index: Int, weight: Double, sum: SIMD3<Double>) in
      let neighbors = ((index - 1)...(index + 1)).map { ($0 + count) % count }
      return (index, neighbors.reduce(0) { $0 + weights[$1] },
        neighbors.reduce(SIMD3<Double>.zero) { $0 + sums[$1] })
    }.sorted { $0.weight > $1.weight }
    guard let first = peaks.first, first.weight > 0 else { return [] }
    var selected: [(Int, SIMD3<Double>)] = []
    for peak in peaks {


      guard peak.weight >= max(Double(pixels.count) * 0.0007, first.weight * 0.22) else { break }
      guard selected.allSatisfy({
        let distance = abs($0.0 - peak.index)
        return min(distance, count - distance) >= 4
      }) else { continue }
      selected.append((peak.index, peak.sum / peak.weight))
      if selected.count == 3 { break }
    }
    return selected.count > 1 ? selected.map(\.1) : []
  }

  private static func coloredField(_ field: [SIMD3<Double>], accents: [SIMD3<Double>],
    strength: Double, time: Double) -> [SIMD3<Double>] {
    guard !accents.isEmpty else { return field }
    let angle = time * 2 * .pi / 25
    let centers = accents.indices.map { index in
      let phase = angle + Double(index) * 2 * .pi / Double(accents.count)
      return SIMD2(0.5 + 0.48 * cos(phase), 0.48 + 0.40 * sin(phase))
    }
    return field.enumerated().map { index, color in
      let row = index / columns
      let location = SIMD2(Double(index % columns) / Double(columns - 1), rows[row])
      var tint = SIMD3<Double>.zero
      for (accent, center) in zip(accents, centers) {
        let offset = location - center
        let spread = exp(-(offset.x * offset.x + offset.y * offset.y) / 0.18)
        tint += accent * (spread * strength * 0.40)
      }
      let mixed = color + tint
      return SIMD3(clamp(mixed.x), clamp(mixed.y), clamp(mixed.z))
    }
  }

  func movingColors(at time: Double, audio: PlaybackBackdropAudioLevel = .silence) -> [SIMD3<Double>] {
    let mean = colors.prefix(Self.columns).reduce(SIMD3<Double>.zero, +) / Double(Self.columns)
    let chroma = max(mean.x, mean.y, mean.z) - min(mean.x, mean.y, mean.z)
    let amplitude = (0.025 + min(0.075, chroma * 0.70)) * (1 - 0.42 * darkArtwork)
    let depth = [1.0, 1.0, 1.0, 0.6, 0.10]
    let field = Self.coloredField(colors, accents: accents, strength: accentDepth, time: time)
    return field.enumerated().map { index, color in
      let row = index / Self.columns, column = index % Self.columns
      let phase = -time * .pi * 2 / 28 + Double(column) * .pi / 2 + Double(row) * 2.4
      let brightness = Self.luma(color)
      let swell = Double(audio.bass) * 0.025 * (0.65 + 0.35 * sin(phase))
      let target = max(0.045, brightness + (sin(phase) * amplitude + swell) * depth[row])
      let moved = color * (target / max(0.001, brightness))
      return SIMD3(Self.clamp(moved.x), Self.clamp(moved.y), Self.clamp(moved.z))
    }
  }

  static func points(at time: Double, audio: PlaybackBackdropAudioLevel = .silence) -> [SIMD2<Float>] {
    let phase = time * .pi * 2 / 32
    return Self.rows.indices.flatMap { row in
      (0..<Self.columns).map { column in
        let x = Float(column) / Float(Self.columns - 1)
        let dx: Float = column == 0 || column == Self.columns - 1 ? 0
          : (0.07 + 0.016 * audio.detail) * Float(sin(phase + Double(row) * 1.7 + Double(column) * 2.1))
        let dy: Float = row == 0 || row == Self.rows.count - 1 ? 0
          : (0.055 + 0.020 * audio.bass) * Float(sin(phase * 0.79 + Double(column) * 1.9 + Double(row)))
        return SIMD2(x + dx, Float(Self.rows[row]) + dy)
      }
    }
  }

  private static func raster(_ colors: [SIMD3<Double>]) -> UIImage? {
    let width = 48, height = 96
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
      let v = Double(y) / Double(height - 1)
      let row = min(Self.rows.count - 2, Self.rows.lastIndex(where: { $0 <= v }) ?? 0)
      let fy = (v - Self.rows[row]) / (Self.rows[row + 1] - Self.rows[row])
      let sy = fy * fy * (3 - 2 * fy)
      for x in 0..<width {
        let u = Double(x) / Double(width - 1) * Double(Self.columns - 1)
        let column = min(Self.columns - 2, Int(u))
        let fx = u - Double(column)
        let sx = fx * fx * (3 - 2 * fx)
        let a = colors[row * Self.columns + column] * (1 - sx) + colors[row * Self.columns + column + 1] * sx
        let b = colors[(row + 1) * Self.columns + column] * (1 - sx) + colors[(row + 1) * Self.columns + column + 1] * sx
        let color = a * (1 - sy) + b * sy
        let offset = (y * width + x) * 4
        bytes[offset] = UInt8((color.x * 255).rounded())
        bytes[offset + 1] = UInt8((color.y * 255).rounded())
        bytes[offset + 2] = UInt8((color.z * 255).rounded())
      }
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
      let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { return nil }
    return UIImage(cgImage: image)
  }
}

struct PlayerBackdropClock {
  private var elapsed = 0.0
  private var started: Date?

  mutating func setRunning(_ running: Bool, at date: Date) {
    if running, started == nil { started = date }
    else if !running, let started {
      elapsed += max(0, date.timeIntervalSince(started))
      self.started = nil
    }
  }
  func time(at date: Date) -> Double {
    elapsed + (started.map { max(0, date.timeIntervalSince($0)) } ?? 0)
  }
}

private struct PlayerColorField: View {
  @Environment(PlayerModel.self) private var player
  let palette: PlayerBackdropPalette
  let moving: Bool
  var audioLevel: (() -> PlaybackBackdropAudioLevel)? = nil
  @State private var clock = PlayerBackdropClock()
  @AppStorage("legacy_mesh_gradient") private var still = false

  var body: some View {
    TimelineView(.animation(paused: !moving || still)) { timeline in
      let time = clock.time(at: timeline.date)
      let audio = moving && !still ? (audioLevel?() ?? player.backdropAudioLevel) : .silence
      if #available(iOS 18, *) {
        MeshGradient(width: PlayerBackdropPalette.columns, height: PlayerBackdropPalette.rows.count,
          points: PlayerBackdropPalette.points(at: time, audio: audio),
          colors: palette.movingColors(at: time, audio: audio).map {
            Color(.sRGB, red: $0.x, green: $0.y, blue: $0.z)
          },
          smoothsColors: true, colorSpace: .device)
      } else {
        GeometryReader { geometry in
          Image(uiImage: palette.fallback).resizable().scaleEffect(1.06)
            .offset(x: sin(time * .pi / 16) * geometry.size.width * 0.02,
              y: cos(time * .pi / 20) * geometry.size.height * 0.015)
        }.clipped()
      }
    }
    .onChange(of: moving, initial: true) { _, running in clock.setRunning(running, at: .now) }
    .allowsHitTesting(false).accessibilityHidden(true)
  }
}
