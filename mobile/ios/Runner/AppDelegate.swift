import AVFoundation
import Flutter
import UIKit
import os

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UIApplication.shared.isIdleTimerDisabled = true // a benchmark or a match must not be interrupted by auto-lock
    // The game's sound plays through the web view, whose default audio session is muted by the ringer switch and
    // gives way to other apps. A game should be heard like a video: play with the switch on silent, and let the
    // player's own music keep playing underneath.
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
    try? AVAudioSession.sharedInstance().setActive(true)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "RtsaiDevice") {
      let channel = FlutterMethodChannel(name: "rtsai/device", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "info": result(DeviceInfo.read())
        case "screenshot": result(Screenshot.jpeg().map { FlutterStandardTypedData(bytes: $0) })
        default: result(FlutterMethodNotImplemented)
        }
      }
    }
  }
}

/// This app's screen as the player sees it, the game and the app's own controls together, for the feedback report.
/// The page alone can only draw itself, without the controls and menus the app puts over it.
enum Screenshot {
  static func jpeg() -> Data? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    format.opaque = true
    var drawn = false
    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
      drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
    }
    return drawn ? image.jpegData(compressionQuality: 0.85) : nil
  }
}

/// What the phone says about itself and this app's own process. The web view's content runs in a separate WebKit
/// process whose memory iOS does not report to the app: the game's own WASM numbers (probe.js) cover that side.
enum DeviceInfo {
  static func read() -> [String: Any] {
    var sys = utsname()
    uname(&sys)
    let model = withUnsafeBytes(of: &sys.machine) { raw in
      String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
    }
    let thermal: String
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: thermal = "nominal"
    case .fair: thermal = "fair"
    case .serious: thermal = "serious"
    case .critical: thermal = "critical"
    @unknown default: thermal = "unknown"
    }
    return [
      "model": model,
      "system": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
      "physicalMemoryMB": Int(ProcessInfo.processInfo.physicalMemory / 1_048_576),
      "appAvailableMemoryMB": Int(os_proc_available_memory() / 1_048_576),
      "appFootprintMB": footprintMB(),
      "thermalState": thermal,
      "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled,
      "cpuCount": ProcessInfo.processInfo.activeProcessorCount,
      // A phone test picks one battle at launch; Dart does not see the environment on iOS (lib/benchmark.dart).
      "scenario": ProcessInfo.processInfo.environment["RTSAI_SCENARIO"] ?? "",
    ]
  }

  static func footprintMB() -> Int {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return kr == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
  }
}
