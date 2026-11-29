import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, UIDocumentInteractionControllerDelegate {
  private var docController: UIDocumentInteractionController?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let registrar = self.registrar(forPlugin: "StlBridgeIosChannel") {
      let channel = FlutterMethodChannel(
        name: "com.stlbridge.app/ios_bridge",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleBridgeCall(call: call, result: result)
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func handleBridgeCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "presentOpenIn":
      guard let args = call.arguments as? [String: Any],
            let filePath = args["filePath"] as? String,
            let uti = args["uti"] as? String else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing filePath or uti", details: nil))
        return
      }
      let forceActivitySheet = (args["forceActivitySheet"] as? Bool) ?? false
      let fileName = args["fileName"] as? String
      presentNativeDocumentMenu(
        filePath: filePath,
        uti: uti,
        fileName: fileName,
        forceActivitySheet: forceActivitySheet,
        result: result
      )

    case "launchCandidateUrls":
      guard let args = call.arguments as? [String: Any],
            let urls = args["urls"] as? [String] else {
        result(nil)
        return
      }
      let universalLinks = (args["universalLinks"] as? [String]) ?? []
      launchFirstAvailableApp(
        schemeUrls: urls,
        universalLinks: universalLinks,
        schemeIndex: 0,
        universalIndex: 0,
        result: result
      )

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func presentNativeDocumentMenu(
    filePath: String,
    uti: String,
    fileName: String?,
    forceActivitySheet: Bool,
    result: @escaping FlutterResult
  ) {
    guard FileManager.default.fileExists(atPath: filePath) else {
      result(FlutterError(code: "FILE_MISSING", message: "File does not exist at \(filePath)", details: nil))
      return
    }

    DispatchQueue.main.async { [weak self] in
      guard let self = self, let topVC = self.topMostViewController() else {
        result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "Unable to find active view controller", details: nil))
        return
      }

      let fileURL = URL(fileURLWithPath: filePath)
      let bounds = topVC.view.bounds
      let anchor = CGRect(
        x: max(16, bounds.midX - 60),
        y: max(20, bounds.maxY - 120),
        width: 120,
        height: 48
      )

      if !forceActivitySheet {
        let controller = UIDocumentInteractionController(url: fileURL)
        controller.delegate = self
        controller.uti = uti
        if let name = fileName, !name.isEmpty {
          controller.name = name
        }
        self.docController = controller

        if controller.presentOpenInMenu(from: anchor, in: topVC.view, animated: true) {
          result("open_in_menu")
          return
        }
      }

      let activityVC = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
      if let popover = activityVC.popoverPresentationController {
        popover.sourceView = topVC.view
        popover.sourceRect = anchor
      }
      topVC.present(activityVC, animated: true) {
        result("activity_sheet")
      }
    }
  }

  /// Tries custom URI schemes directly via `UIApplication.shared.open` (without failing on `canOpenURL`
  /// privacy filters) and then tries Apple Universal Links with `.universalLinksOnly: true` so native
  /// apps like Bambu Handy (`https://makerworld.com/...`) wake up directly instead of opening Safari!
  private func launchFirstAvailableApp(
    schemeUrls: [String],
    universalLinks: [String],
    schemeIndex: Int,
    universalIndex: Int,
    result: @escaping FlutterResult
  ) {
    if schemeIndex < schemeUrls.count {
      let raw = schemeUrls[schemeIndex]
      guard let url = URL(string: raw) else {
        launchFirstAvailableApp(
          schemeUrls: schemeUrls,
          universalLinks: universalLinks,
          schemeIndex: schemeIndex + 1,
          universalIndex: universalIndex,
          result: result
        )
        return
      }

      DispatchQueue.main.async { [weak self] in
        UIApplication.shared.open(url, options: [:]) { success in
          if success {
            result(raw)
          } else {
            self?.launchFirstAvailableApp(
              schemeUrls: schemeUrls,
              universalLinks: universalLinks,
              schemeIndex: schemeIndex + 1,
              universalIndex: universalIndex,
              result: result
            )
          }
        }
      }
      return
    }

    if universalIndex < universalLinks.count {
      let raw = universalLinks[universalIndex]
      guard let url = URL(string: raw) else {
        launchFirstAvailableApp(
          schemeUrls: schemeUrls,
          universalLinks: universalLinks,
          schemeIndex: schemeIndex,
          universalIndex: universalIndex + 1,
          result: result
        )
        return
      }

      DispatchQueue.main.async { [weak self] in
        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { success in
          if success {
            result(raw)
          } else {
            self?.launchFirstAvailableApp(
              schemeUrls: schemeUrls,
              universalLinks: universalLinks,
              schemeIndex: schemeIndex,
              universalIndex: universalIndex + 1,
              result: result
            )
          }
        }
      }
      return
    }

    result(nil)
  }

  private func topMostViewController() -> UIViewController? {
    var rootVC: UIViewController? = self.window?.rootViewController
    if rootVC == nil {
      for scene in UIApplication.shared.connectedScenes {
        if let windowScene = scene as? UIWindowScene {
          for w in windowScene.windows where w.isKeyWindow {
            rootVC = w.rootViewController
            break
          }
        }
        if rootVC != nil { break }
      }
    }
    var current = rootVC
    while let presented = current?.presentedViewController {
      current = presented
    }
    if let nav = current as? UINavigationController {
      return nav.visibleViewController ?? nav
    }
    return current
  }

  func documentInteractionControllerViewControllerForPreview(
    _ controller: UIDocumentInteractionController
  ) -> UIViewController {
    return topMostViewController() ?? UIViewController()
  }
}
