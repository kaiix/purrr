import AppKit
import SwiftUI

extension Notification.Name {
  static let purrrShowSettings = Notification.Name("purrr.showSettings")
}

final class PurrrAppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    let defaults = UserDefaults.standard
    if !defaults.bool(forKey: "didShowInitialSettings") {
      defaults.set(true, forKey: "didShowInitialSettings")
      DispatchQueue.main.async {
        NotificationCenter.default.post(name: .purrrShowSettings, object: nil)
      }
    }
  }
}

@main
struct PurrrApp: App {
  @NSApplicationDelegateAdaptor(PurrrAppDelegate.self) private var appDelegate
  @StateObject private var settings: AppSettings
  @StateObject private var history: HistoryStore
  @StateObject private var model: AppModel

  init() {
    let settings = AppSettings.live()
    let history = HistoryStore()
    _settings = StateObject(wrappedValue: settings)
    _history = StateObject(wrappedValue: history)
    let model = AppModel(settings: settings, history: history)
    _model = StateObject(wrappedValue: model)
    DispatchQueue.main.async {
      model.prepareForShortcuts()
      // An update can need a newer model than the one already downloaded.
      if settings.speechEngine == .onDevice { model.speechModel.downloadUpdate() }
    }
  }

  var body: some Scene {
    MenuBarExtra {
      MenuBarView(model: model, settings: settings, history: history)
    } label: {
      Image(nsImage: Self.menuBarIcon)
        .accessibilityLabel("Purrr")
    }
    .menuBarExtraStyle(.menu)
    .commands {
      CommandGroup(replacing: .appSettings) {
        Button("Settings…") {
          model.showSettings()
        }
        .keyboardShortcut(",", modifiers: .command)
      }
      CommandGroup(before: .windowSize) {
        Button("Close Window") {
          NSApp.keyWindow?.performClose(nil)
        }
        .keyboardShortcut("w", modifiers: .command)
      }
      CommandGroup(after: .windowList) {
        Button("History") {
          model.showHistory()
        }
        .keyboardShortcut("y", modifiers: .command)
      }
      CommandGroup(replacing: .help) {}
    }
  }

  private static let menuBarIcon: NSImage = {
    guard
      let url = Bundle.main.url(forResource: "PurrrMenuBarIcon", withExtension: "png"),
      let image = NSImage(contentsOf: url)
    else {
      return NSImage(
        systemSymbolName: "waveform",
        accessibilityDescription: "Purrr"
      ) ?? NSImage()
    }

    image.isTemplate = true
    image.size = NSSize(width: 18, height: 17)
    image.accessibilityDescription = "Purrr"
    return image
  }()
}
