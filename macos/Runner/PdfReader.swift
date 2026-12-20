import Cocoa
import FlutterMacOS
import PDFKit

/// Turns PDF pages into images, using only what macOS has built in.
enum PdfReader {
  private static let longestSide: CGFloat = 1536
  private static let worker = DispatchQueue(label: "open_spark.files", qos: .userInitiated)

  private enum Failure: Error { case locked, unreadable }

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "open_spark/files", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "pdf",
          let arguments = call.arguments as? [String: Any],
          let path = arguments["path"] as? String,
          let maxPages = arguments["maxPages"] as? Int
        else {
          result(FlutterMethodNotImplemented)
          return
        }
        worker.async {
          let answer: Any
          do {
            answer = try read(URL(fileURLWithPath: path), maxPages: maxPages)
          } catch Failure.locked {
            answer = FlutterError(code: "locked", message: nil, details: nil)
          } catch {
            answer = FlutterError(code: "unreadable", message: nil, details: nil)
          }
          DispatchQueue.main.async { result(answer) }
        }
      }
  }

  private static func read(_ url: URL, maxPages: Int) throws -> [String: Any] {
    guard let pdf = PDFDocument(url: url) else { throw Failure.unreadable }
    if pdf.isLocked { throw Failure.locked }
    let pages = try (0..<min(pdf.pageCount, maxPages)).map { index in
      try autoreleasepool {
        guard let page = pdf.page(at: index) else { throw Failure.unreadable }
        return try jpeg(page)
      }
    }
    return ["pages": pages, "count": pdf.pageCount]
  }

  private static func jpeg(_ page: PDFPage) throws -> FlutterStandardTypedData {
    var size = page.bounds(for: .cropBox).size
    if page.rotation % 180 != 0 { size = NSSize(width: size.height, height: size.width) }
    guard size.width > 0, size.height > 0 else { throw Failure.unreadable }
    let scale = longestSide / max(size.width, size.height)
    size = NSSize(
      width: max(1, (size.width * scale).rounded()),
      height: max(1, (size.height * scale).rounded()))
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { throw Failure.unreadable }

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let area = NSRect(origin: .zero, size: size)
    NSColor.white.setFill()
    area.fill()
    page.thumbnail(of: size, for: .cropBox).draw(in: area)
    context.flushGraphics()
    guard let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    else { throw Failure.unreadable }
    return FlutterStandardTypedData(bytes: data)
  }
}
