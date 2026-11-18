import Cocoa
import FlutterMacOS
import IOKit

class MainFlutterWindow: NSWindow {
  private static let usbQueue = DispatchQueue(label: "ai_servo_studio.usb", qos: .userInitiated)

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
      switch call.method {
      case "hasSigmaUsb":
        if let detected = MainFlutterWindow.hasSigmaUsb() {
          result(detected)
        } else {
          result(FlutterError(code: "usb_registry", message: nil, details: nil))
        }
      case "readSigmaUsbSnapshot", "readSigmaUsbParameters":
        guard let station = call.arguments as? Int, (1...239).contains(station) else {
          result(FlutterError(code: "station", message: nil, details: nil))
          return
        }
        let parameters = call.method == "readSigmaUsbParameters"
        MainFlutterWindow.usbQueue.async {
          let response = parameters
            ? MainFlutterWindow.readSigmaUsbParameters(station: UInt8(station))
            : MainFlutterWindow.readSigmaUsbSnapshot(station: UInt8(station))
          DispatchQueue.main.async { result(response) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
    title = "AI Servo Studio"
    contentMinSize = NSSize(width: 560, height: 460)
  }

  private static func readSigmaUsbSnapshot(station: UInt8) -> Any {
    var model = [CChar](repeating: 0, count: 17)
    var words = [UInt16](repeating: 0, count: 4)
    let status = model.withUnsafeMutableBufferPointer { modelBuffer in
      words.withUnsafeMutableBufferPointer { wordBuffer in
        SigmaUsbReadSnapshot(station, modelBuffer.baseAddress!, wordBuffer.baseAddress!)
      }
    }
    if status == SigmaUsbSuccess {
      return ["model": String(cString: model), "words": words.map(Int.init)] as [String: Any]
    }
    return usbError(status)
  }

  private static func readSigmaUsbParameters(station: UInt8) -> Any {
    var model = [CChar](repeating: 0, count: 17)
    var parameters = [SigmaUsbParameter](repeating: SigmaUsbParameter(),
                                          count: Int(SIGMA_USB_PARAMETER_COUNT))
    let status = model.withUnsafeMutableBufferPointer { modelBuffer in
      parameters.withUnsafeMutableBufferPointer { parameterBuffer in
        SigmaUsbReadParameters(station, modelBuffer.baseAddress!, parameterBuffer.baseAddress!)
      }
    }
    guard status == SigmaUsbSuccess else { return usbError(status) }
    let rows = parameters.map { [Int($0.number), Int($0.raw), Int($0.size)] }
    return ["model": String(cString: model), "parameters": rows] as [String: Any]
  }

  private static func usbError(_ status: SigmaUsbResult) -> FlutterError {
    let code: String
    switch status {
    case SigmaUsbNotFound: code = "not_found"
    case SigmaUsbMultipleDevices: code = "multiple"
    case SigmaUsbNoResponse: code = "no_response"
    case SigmaUsbInvalidResponse: code = "invalid_response"
    default: code = "usb_unavailable"
    }
    return FlutterError(code: code, message: nil, details: nil)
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
