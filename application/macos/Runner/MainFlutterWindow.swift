import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.backgroundColor = NSColor(srgbRed: 9 / 255.0, green: 9 / 255.0, blue: 11 / 255.0, alpha: 1.0)
    self.isOpaque = true

    RegisterGeneratedPlugins(registry: flutterViewController)

    let pickerChannel = FlutterMethodChannel(
      name: "ai.bluwine.wineguard/picker",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    pickerChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "pickDirectory" else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.main.async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Select"
        panel.title = "Select Repository Folder for Wineguard"
        if let window = self {
          panel.beginSheetModal(for: window) { response in
            result(response == .OK ? panel.url?.path : nil)
          }
        } else {
          let response = panel.runModal()
          result(response == .OK ? panel.url?.path : nil)
        }
      }
    }

    super.awakeFromNib()
  }
}
