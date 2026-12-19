import Flutter
import ImageIO
import PDFKit
import UIKit

/// Turns picked files into what a model accepts, using only what iOS has built in.
/// The Android version is in MainActivity.kt.
enum FileReader {
  private static let longestSide: CGFloat = 1536
  private static let worker = DispatchQueue(label: "spark_chat.files", qos: .userInitiated)

  private enum Failure: Error { case locked, unreadable }

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "spark_chat/files", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard let arguments = call.arguments as? [String: Any],
          let path = arguments["path"] as? String
        else {
          result(FlutterMethodNotImplemented)
          return
        }
        let url = URL(fileURLWithPath: path)
        let maxPages = arguments["maxPages"] as? Int ?? 1
        worker.async {
          let answer: Any
          do {
            switch call.method {
            case "image": answer = try readImage(url)
            case "pdf": answer = try readPdf(url, maxPages: maxPages)
            default: answer = FlutterMethodNotImplemented
            }
          } catch Failure.locked {
            answer = FlutterError(code: "locked", message: nil, details: nil)
          } catch {
            answer = FlutterError(code: "unreadable", message: nil, details: nil)
          }
          DispatchQueue.main.async { result(answer) }
        }
      }
  }

  /// Scales down and drops metadata such as the place a photo was taken.
  private static func readImage(_ url: URL) throws -> FlutterStandardTypedData {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: longestSide,
    ]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { throw Failure.unreadable }
    return try jpeg(UIImage(cgImage: image), size: CGSize(width: image.width, height: image.height))
  }

  private static func readPdf(_ url: URL, maxPages: Int) throws -> [String: Any] {
    guard let pdf = PDFDocument(url: url) else { throw Failure.unreadable }
    if pdf.isLocked { throw Failure.locked }
    let pages = try (0..<min(pdf.pageCount, maxPages)).map { index in
      try autoreleasepool {
        guard let page = pdf.page(at: index) else { throw Failure.unreadable }
        var size = page.bounds(for: .cropBox).size
        if page.rotation % 180 != 0 { size = CGSize(width: size.height, height: size.width) }
        guard size.width > 0, size.height > 0 else { throw Failure.unreadable }
        let scale = longestSide / max(size.width, size.height)
        size = CGSize(
          width: max(1, (size.width * scale).rounded()),
          height: max(1, (size.height * scale).rounded()))
        return try jpeg(page.thumbnail(of: size, for: .cropBox), size: size)
      }
    }
    return ["pages": pages, "count": pdf.pageCount]
  }

  /// JPEG has no transparency, so the image is drawn on white.
  private static func jpeg(_ image: UIImage, size: CGSize) throws -> FlutterStandardTypedData {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let data = UIGraphicsImageRenderer(size: size, format: format)
      .jpegData(withCompressionQuality: 0.85) { context in
        let area = CGRect(origin: .zero, size: size)
        UIColor.white.setFill()
        context.fill(area)
        image.draw(in: area)
      }
    if data.isEmpty { throw Failure.unreadable }
    return FlutterStandardTypedData(bytes: data)
  }
}
