import Cocoa
import FlutterMacOS
import IOKit

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    FlutterMethodChannel(
      name: "ai_servo_studio/usb",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { call, result in
      guard call.method == "hasSigmaUsb" else {
        result(FlutterMethodNotImplemented)
        return
      }
      if let detected = MainFlutterWindow.hasSigmaUsb() {
        result(detected)
      } else {
        result(FlutterError(code: "usb_registry", message: nil, details: nil))
      }
    }

    super.awakeFromNib()
    title = "AI Servo Studio"
    contentMinSize = NSSize(width: 560, height: 460)
  }

  private static func hasSigmaUsb() -> Bool? {
    var devices: io_iterator_t = 0
    guard IOServiceGetMatchingServices(
      kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &devices
    ) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(devices) }
    while case let device = IOIteratorNext(devices), device != 0 {
      defer { IOObjectRelease(device) }
      let vendor = IORegistryEntryCreateCFProperty(
        device, "idVendor" as CFString, kCFAllocatorDefault, 0
      )?.takeRetainedValue() as? NSNumber
      let product = IORegistryEntryCreateCFProperty(
        device, "idProduct" as CFString, kCFAllocatorDefault, 0
      )?.takeRetainedValue() as? NSNumber
      if vendor?.intValue == 0x137C && product?.intValue == 0x0250 {
        return true
      }
    }
    return false
  }
}
