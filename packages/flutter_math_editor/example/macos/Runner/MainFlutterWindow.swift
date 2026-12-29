import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    // Match the Linux runner's 1280x720 default (my_application.cc) so the
    // playground and its integration flows see the same viewport on every
    // desktop host.
    self.setContentSize(NSSize(width: 1280, height: 720))
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
