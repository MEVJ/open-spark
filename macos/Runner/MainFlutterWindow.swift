import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "Open Spark"
    self.contentMinSize = NSSize(width: 760, height: 520)
    self.setContentSize(NSSize(width: 1180, height: 780))
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    PdfReader.register(with: flutterViewController.engine.binaryMessenger)
    Voice.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
