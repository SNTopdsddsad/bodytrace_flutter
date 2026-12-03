import CoreImage
import Flutter
import ImageIO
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
    case "isSupported":
      if #available(iOS 17, *) {
        result(["supported": true, "engine": Self.engine])
      } else {
        result(["supported": false, "engine": "none", "reason": "当前系统支持原图拍立得预览。"])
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
        if value > 0 {
          minX = min(minX, x)
          minY = min(minY, y)
          maxX = max(maxX, x)
          maxY = max(maxY, y)
        }
      }
    }
    let ratio = Double(count) / Double(image.width * image.height)
    guard (0.03...0.94).contains(ratio) else {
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
    let side = CGFloat(edge)
    let canvas = CGRect(x: 0, y: 0, width: side, height: side)
    let scale = (side - 2 * (border + padding)) / max(bounds.width, bounds.height)
    let resized = CIImage(cgImage: cropped).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let placed = resized.transformed(by: CGAffineTransform(
      translationX: (side - resized.extent.width) / 2,
      y: (side - resized.extent.height) / 2
    )).composited(over: clear.cropped(to: canvas))
    let silhouette = CIImage(color: .white).cropped(to: canvas).applyingFilter(
      "CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: placed])
    let outline = silhouette.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: border])
    let sticker = placed.composited(over: outline).cropped(to: canvas)
    guard let color = CGColorSpace(name: CGColorSpace.sRGB),
          let png = renderer.pngRepresentation(of: sticker, format: .RGBA8, colorSpace: color) else {
      throw CutoutError.encoding
    }
    return ["status": "ok", "pngBytes": FlutterStandardTypedData(bytes: png), "foregroundRatio": ratio]
  }
}
