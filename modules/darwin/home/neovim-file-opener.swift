import AppKit
import CoreServices
import Foundation
import UniformTypeIdentifiers

let bundleIdentifier = "@BUNDLE_ID@"
let extensions = "@EXTENSIONS@".split(separator: " ").map(String.init)

// macOS asks the user to confirm each handler change, so leave matching handlers alone.
func editorHandler(_ type: UTType) -> String? {
  LSCopyDefaultRoleHandlerForContentType(type.identifier as CFString, LSRolesMask.editor)?
    .takeRetainedValue() as String?
}

func handles(_ type: UTType, _ bundle: String) -> Bool {
  editorHandler(type)?.caseInsensitiveCompare(bundle) == .orderedSame
}

if CommandLine.arguments.contains("--set-defaults") {
  for ext in extensions {
    guard let type = UTType(filenameExtension: ext) else {
      fputs("sysinit file opener: no content type for .\(ext)\n", stderr)
      continue
    }
    if handles(type, bundleIdentifier) { continue }
    let status = LSSetDefaultRoleHandlerForContentType(
      type.identifier as CFString,
      LSRolesMask.editor,
      bundleIdentifier as CFString
    )
    guard status == noErr else {
      fputs("sysinit file opener: failed to set .\(ext): \(status)\n", stderr)
      exit(1)
    }
  }

  for ext in ["xcodeproj", "xcworkspace", "swift"] {
    guard let type = UTType(filenameExtension: ext) else { continue }
    if handles(type, "com.apple.dt.xcode") { continue }
    let status = LSSetDefaultRoleHandlerForContentType(
      type.identifier as CFString,
      LSRolesMask.editor,
      "com.apple.dt.xcode" as CFString
    )
    guard status == noErr else {
      fputs("sysinit file opener: failed to set .\(ext) to Xcode: \(status)\n", stderr)
      exit(1)
    }
  }

  if let goType = UTType(filenameExtension: "go"),
    NSWorkspace.shared.urlForApplication(toOpen: goType)?.standardizedFileURL
      != Bundle.main.bundleURL.standardizedFileURL
  {
    let completed = DispatchSemaphore(value: 0)
    NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: goType) { error in
      if let error {
        fputs("sysinit file opener: failed to set .go: \(error.localizedDescription)\n", stderr)
        exit(1)
      }
      completed.signal()
    }
    let deadline = Date().addingTimeInterval(30)
    while completed.wait(timeout: .now()) == .timedOut {
      guard Date() < deadline else {
        fputs("sysinit file opener: timed out setting .go handler\n", stderr)
        exit(1)
      }
      RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
  }

  let mailtoHandler = LSCopyDefaultHandlerForURLScheme("mailto" as CFString)?
    .takeRetainedValue() as String?
  let mailtoStatus = mailtoHandler?.caseInsensitiveCompare("org.mozilla.firefox") == .orderedSame
    ? noErr
    : LSSetDefaultHandlerForURLScheme(
    "mailto" as CFString,
    "org.mozilla.firefox" as CFString
  )
  guard mailtoStatus == noErr else {
    fputs("sysinit file opener: failed to set mailto to Firefox: \(mailtoStatus)\n", stderr)
    exit(1)
  }

  let mailClient = LSCopyDefaultRoleHandlerForContentType(
    "com.apple.default-app.mail-client" as CFString, LSRolesMask.all
  )?.takeRetainedValue() as String?
  let mailClientStatus = mailClient?.caseInsensitiveCompare("org.mozilla.firefox") == .orderedSame
    ? noErr
    : LSSetDefaultRoleHandlerForContentType(
      "com.apple.default-app.mail-client" as CFString,
      LSRolesMask.all,
      "org.mozilla.firefox" as CFString
    )
  guard mailClientStatus == noErr else {
    fputs("sysinit file opener: failed to set the default mail client: \(mailClientStatus)\n", stderr)
    exit(1)
  }

  exit(0)
}

func launch(_ executable: String, _ arguments: [String]) {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: executable)
  process.arguments = arguments
  do {
    try process.run()
  } catch {
    fputs("sysinit file opener: \(error.localizedDescription)\n", stderr)
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  func application(_ application: NSApplication, open urls: [URL]) {
    // Rex makes only web and file links clickable, so the review hook prints
    // the URL of a file that holds the review link.
    let reviews = urls.filter { $0.isFileURL && $0.pathExtension == "review" }
    for file in reviews {
      if let link = try? String(contentsOf: file, encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines), link.hasPrefix("review://")
      {
        launch("@REVIEW_LINK@", ["--dispatch", link])
      }
    }
    let files = urls.filter { $0.isFileURL && $0.pathExtension != "review" }.map(\.path)
    if let first = files.first {
      let workingDirectory = URL(fileURLWithPath: first).deletingLastPathComponent().path
      launch("@REX_RUN@", ["--cwd", workingDirectory, "--", "@NVIM@", "--"] + files)
    }
    // A clicked review link opens beside the focused Rex pane.
    for link in urls where link.scheme == "review" {
      launch("@REVIEW_LINK@", ["--dispatch", link.absoluteString])
    }
    application.terminate(nil)
  }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
