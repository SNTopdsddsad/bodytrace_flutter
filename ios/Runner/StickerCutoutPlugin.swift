import CoreImage
import Flutter
import ImageIO
import UniformTypeIdentifiers
import Vision

final class StickerCutoutPlugin: NSObject, FlutterPlugin {
  private static let engine = "ios_vision"
  private static let processing = DispatchSemaphore(value: 1)
  private static let renderer = CIContext(options: [.cacheIntermediates: false])

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "com.bodytrace/sticker_cutout", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(StickerCutoutPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "deviceInfo":
      #if targetEnvironment(simulator)
      let isSimulator = true
      #else
      let isSimulator = false
      #endif
      result(["isSimulator": isSimulator, "systemMajorVersion": ProcessInfo.processInfo.operatingSystemVersion.majorVersion])
    case "isSupported":
      if #available(iOS 17, *) {
        result(["supported": true, "engine": Self.engine])
      } else {
        result(["supported": false, "engine": "none", "reason": "当前系统支持原图拍立得预览。"])
      }
    case "warmUp":
      if #available(iOS 17, *) {
        result(["status": "ok", "engine": Self.engine, "durationMs": 0])
      } else {
        result(["status": "unsupported", "engine": "none", "durationMs": 0])
      }
    case "generateSticker":
      guard #available(iOS 17, *) else {
        result(["status": "unsupported", "engine": "none", "durationMs": 0])
        return
      }
      let args = call.arguments as? [String: Any]
      let edge = (args?["maxEdgePx"] as? NSNumber)?.intValue ?? 512
      let border = CGFloat((args?["borderWidthPx"] as? NSNumber)?.doubleValue ?? 16)
      let padding = CGFloat((args?["paddingPx"] as? NSNumber)?.doubleValue ?? 16)
      guard let bytes = (args?["bytes"] as? FlutterStandardTypedData)?.data,
            !bytes.isEmpty, bytes.count <= 8 * 1024 * 1024, (32...512).contains(edge),
            border.isFinite, padding.isFinite, border >= 0, padding >= 0,
            2 * (border + padding) < CGFloat(edge) else {
        result(["status": "error", "engine": Self.engine, "durationMs": 0, "message": "无法读取照片或贴纸尺寸。"])
        return
      }
      guard Self.processing.wait(timeout: .now()) == .success else {
        result(["status": "error", "engine": Self.engine, "durationMs": 0, "message": "贴纸处理中。"])
        return
      }
      let start = ProcessInfo.processInfo.systemUptime
      DispatchQueue.global(qos: .userInitiated).async {
        defer { Self.processing.signal() }
        var reply: [String: Any]
        do {
          reply = try autoreleasepool {
            try Self.makeSticker(bytes, edge: edge, border: border, padding: padding)
          }
        } catch {
          reply = ["status": "error", "message": "暂时无法生成贴纸，仍可保存原图。"]
        }
        reply["engine"] = Self.engine
        reply["durationMs"] = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
        let response = reply
        DispatchQueue.main.async { result(response) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private enum CutoutError: Error { case image, mask, encoding }

  @available(iOS 17, *)
  private static func makeSticker(_ bytes: Data, edge: Int, border: CGFloat, padding: CGFloat) throws -> [String: Any] {
    guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
          let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
          width.doubleValue > 0, height.doubleValue > 0,
          width.doubleValue * height.doubleValue <= 40_000_000 else { throw CutoutError.image }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: min(edge, max(width.intValue, height.intValue))
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      throw CutoutError.image
    }
    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
    try handler.perform([request])
    guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
      return ["status": "no_subject", "foregroundRatio": 0.0]
    }
    let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
    let mask = CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()])
    let picture = CIImage(cgImage: image)
    let extent = picture.extent
    guard let maskImage = renderer.createCGImage(mask, from: extent, format: .L8,
                                                 colorSpace: CGColorSpaceCreateDeviceGray()),
          let data = maskImage.dataProvider?.data, let alpha = CFDataGetBytePtr(data),
          maskImage.bitsPerPixel == 8 else { throw CutoutError.mask }
    var count = 0
    var minX = image.width, minY = image.height, maxX = -1, maxY = -1
    for y in 0..<image.height {
      let row = y * maskImage.bytesPerRow
      for x in 0..<image.width {
        let value = alpha[row + x]
        if value >= 128 { count += 1 }
        if value >= 16 {
          minX = min(minX, x)
          minY = min(minY, y)
          maxX = max(maxX, x)
          maxY = max(maxY, y)
        }
      }
    }
    let ratio = Double(count) / Double(image.width * image.height)
    guard (0.03...0.94).contains(ratio), maxX >= minX, maxY >= minY else {
      return ["status": "no_subject", "foregroundRatio": ratio]
    }
    let clear = CIImage(color: .clear)
    let subject = picture.applyingFilter("CIBlendWithMask", parameters: [
      kCIInputBackgroundImageKey: clear.cropped(to: extent), kCIInputMaskImageKey: mask
    ])
    let bounds = CGRect(x: CGFloat(minX), y: CGFloat(minY),
                        width: CGFloat(maxX - minX + 1), height: CGFloat(maxY - minY + 1))
    guard let cropped = renderer.createCGImage(subject, from: extent)?.cropping(to: bounds) else {
      throw CutoutError.mask
    }
    guard let png = renderStickerPng(cropped: cropped, edge: edge, border: Float(border), padding: Float(padding)) else {
      throw CutoutError.encoding
    }
    return ["status": "ok", "pngBytes": FlutterStandardTypedData(bytes: png), "foregroundRatio": ratio]
  }

  /// Renders the cropped subject onto an `edge × edge` transparent canvas and
  /// adds a smooth, rounded die-cut white outline using exact 2D Euclidean
  /// distance transform (matching Android's `StickerMask.whiteOutline`).
  private static func renderStickerPng(cropped: CGImage, edge: Int, border: Float, padding: Float) -> Data? {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    var pixels = [UInt8](repeating: 0, count: edge * edge * 4)
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    let renderedImage: CGImage? = pixels.withUnsafeMutableBytes { rawBuffer in
      guard let baseAddress = rawBuffer.baseAddress,
            let context = CGContext(
              data: baseAddress,
              width: edge,
              height: edge,
              bitsPerComponent: 8,
              bytesPerRow: edge * 4,
              space: colorSpace,
              bitmapInfo: bitmapInfo
            ) else { return nil }
      context.interpolationQuality = .high
      let side = CGFloat(edge)
      let inset = CGFloat(border + padding)
      let scale = (side - 2 * inset) / max(CGFloat(cropped.width), CGFloat(cropped.height))
      let drawWidth = CGFloat(cropped.width) * scale
      let drawHeight = CGFloat(cropped.height) * scale
      let target = CGRect(
        x: (side - drawWidth) / 2,
        y: (side - drawHeight) / 2,
        width: drawWidth,
        height: drawHeight
      )
      context.draw(cropped, in: target)
      if border > 0 {
        let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)
        applyEuclideanWhiteOutline(pixels: bytes, edge: edge, radius: border)
      }
      return context.makeImage()
    }
    guard let stickerImage = renderedImage else { return nil }
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
      output as CFMutableData,
      UTType.png.identifier as CFString,
      1,
      nil
    ) else { return nil }
    CGImageDestinationAddImage(destination, stickerImage, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return output as Data
  }

  /// Exact O(N^2) squared Euclidean distance transform (Felzenszwalb &
  /// Huttenlocher), compositing foreground pixels over an anti-aliased pure
  /// white die-cut outline in-place (premultiplied RGBA8).
  private static func applyEuclideanWhiteOutline(pixels: UnsafeMutablePointer<UInt8>, edge: Int, radius: Float) {
    let total = edge * edge
    var distances = [Float](repeating: 0, count: total)
    var input = [Float](repeating: 0, count: edge)
    var output = [Float](repeating: 0, count: edge)
    var vertices = [Int](repeating: 0, count: edge)
    var limits = [Float](repeating: 0, count: edge + 1)

    func transformLine() {
      var k = 0
      vertices[0] = 0
      limits[0] = -.infinity
      limits[1] = .infinity
      for q in 1..<edge {
        var intersection: Float
        while true {
          let v = vertices[k]
          intersection = ((input[q] - input[v]) + Float(q * q - v * v)) / Float(2 * (q - v))
          if intersection > limits[k] { break }
          k -= 1
        }
        k += 1
        vertices[k] = q
        limits[k] = intersection
        limits[k + 1] = .infinity
      }
      k = 0
      for q in 0..<edge {
        let fq = Float(q)
        while limits[k + 1] < fq { k += 1 }
        let delta = Float(q - vertices[k])
        output[q] = delta * delta + input[vertices[k]]
      }
    }

    let far = Float(4 * total)
    for y in 0..<edge {
      let rowStart = y * edge
      for x in 0..<edge {
        input[x] = pixels[(rowStart + x) * 4 + 3] >= 140 ? 0 : far
      }
      transformLine()
      for x in 0..<edge {
        distances[rowStart + x] = output[x]
      }
    }

    for x in 0..<edge {
      for y in 0..<edge {
        input[y] = distances[y * edge + x]
      }
      transformLine()
      for y in 0..<edge {
        let coverage = min(max((radius + 1 - output[y].squareRoot()) / 2, 0), 1)
        let w = Int((coverage * 255).rounded())
        if w == 0 { continue }
        let idx = (y * edge + x) * 4
        let srcA = Int(pixels[idx + 3])
        if srcA == 255 { continue }
        let invA = 255 - srcA
        let blend = (w * invA + 127) / 255
        pixels[idx] = UInt8(min(255, Int(pixels[idx]) + blend))
        pixels[idx + 1] = UInt8(min(255, Int(pixels[idx + 1]) + blend))
        pixels[idx + 2] = UInt8(min(255, Int(pixels[idx + 2]) + blend))
        pixels[idx + 3] = UInt8(min(255, srcA + blend))
      }
    }
  }
}
