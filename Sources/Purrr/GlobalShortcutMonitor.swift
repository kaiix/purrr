import AppKit
import ApplicationServices
import Carbon
import Foundation

private func purrrHotKeyHandler(
  _ nextHandler: EventHandlerCallRef?,
  _ event: EventRef?,
  _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
  guard let event, let userData else { return noErr }
  var identifier = EventHotKeyID()
  let status = GetEventParameter(
    event,
    EventParamName(kEventParamDirectObject),
    EventParamType(typeEventHotKeyID),
    nil,
    MemoryLayout<EventHotKeyID>.size,
    nil,
    &identifier
  )
  guard status == noErr else { return status }
  let monitor = Unmanaged<GlobalShortcutMonitor>.fromOpaque(userData).takeUnretainedValue()
  let triggeredAt = ProcessInfo.processInfo.systemUptime
  DispatchQueue.main.async {
    monitor.handleCarbonHotKey(identifier.id, triggeredAt: triggeredAt)
  }
  return noErr
}

private func purrrEventTapHandler(
  _ proxy: CGEventTapProxy,
  _ type: CGEventType,
  _ event: CGEvent,
  _ userData: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  guard let userData else { return Unmanaged.passUnretained(event) }
  let monitor = Unmanaged<GlobalShortcutMonitor>.fromOpaque(userData).takeUnretainedValue()

  if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
    monitor.onUserInteraction?()
    monitor.enableEventTap()
    monitor.endPressIfKeyIsUp()
    return Unmanaged.passUnretained(event)
  }

  return monitor.consume(type: type, event: event)
    ? nil
    : Unmanaged.passUnretained(event)
}

final class GlobalShortcutMonitor {
  struct KeyEvent {
    let kind: KeyPressDetector.Event.Kind
    let binding: KeyBinding
    let mode: SessionMode
    let time: TimeInterval
  }

  /// Delivered on the main queue.
  var onKey: ((KeyEvent) -> Void)?
  var onRegistrationChange: ((String?) -> Void)?
  var onKeyDown: ((SubmissionKeyEvent) -> Void)?
  var onPointerDown: ((CGPoint) -> Void)?
  /// Any click, or any key press other than a Purrr shortcut. Also reported when one may have been
  /// missed because the event tap stopped.
  var onUserInteraction: (() -> Void)?
  /// Purrr's own paste is about to leave the event tap for the destination app.
  var onPasteReleased: (() -> Void)?

  private let signature: OSType = 0x5075_7272  // "Purr"
  private var eventHandler: EventHandlerRef?
  private var hotKeys: [EventHotKeyRef] = []
  private var eventTap: CFMachPort?
  private var eventTapSource: CFRunLoopSource?
  private var bindings: [(binding: KeyBinding, mode: SessionMode)] = []
  private var consumedKeyCodes: Set<UInt32> = []
  private var detector = KeyPressDetector(triggers: [])
  private var holdConfirmation: DispatchWorkItem?

  /// Without an event tap, or while suspended, clicks and key presses go unnoticed.
  var observesUserInteraction: Bool { eventTap != nil && !isSuspended }

  /// Lets every key through while a new binding is being recorded.
  var isSuspended = false {
    didSet {
      guard isSuspended else { return }
      report(detector.abort())
      onUserInteraction?()
    }
  }

  init() {
    var eventType = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed)
    )
    InstallEventHandler(
      GetApplicationEventTarget(),
      purrrHotKeyHandler,
      1,
      &eventType,
      Unmanaged.passUnretained(self).toOpaque(),
      &eventHandler
    )
  }

  deinit {
    unregisterAll()
    if let eventHandler {
      RemoveEventHandler(eventHandler)
    }
  }

  func register(dictate: [KeyBinding], translate: [KeyBinding]) {
    unregisterAll()
    setBindings(dictate: dictate, translate: translate)

    if installEventTap() {
      onRegistrationChange?(nil)
      return
    }

    let failed = bindings.enumerated().compactMap { index, entry -> String? in
      guard let shortcut = entry.binding.trigger.shortcut else { return nil }
      return registerCarbonHotKey(shortcut, id: UInt32(index)) ? nil : shortcut.displayName
    }

    if failed.isEmpty {
      // Carbon hot keys report neither a lone modifier nor a release.
      let needsEventTap = bindings.contains {
        $0.binding.trigger.modifier != nil || $0.binding.behavior == .hold
      }
      onRegistrationChange?(
        needsEventTap ? "Allow Accessibility to hold keys or use a modifier on its own." : nil)
    } else {
      onRegistrationChange?(
        "Couldn’t reserve \(failed.joined(separator: " and ")). Allow Accessibility or choose another shortcut."
      )
    }
  }

  /// Sets what `consume` matches, without reserving anything system-wide.
  func setBindings(dictate: [KeyBinding], translate: [KeyBinding]) {
    bindings = dictate.map { ($0, .dictate) } + translate.map { ($0, .translate) }
    detector = KeyPressDetector(triggers: bindings.map(\.binding.trigger))
  }

  fileprivate func handleCarbonHotKey(_ identifier: UInt32, triggeredAt: TimeInterval) {
    guard !isSuspended, bindings.indices.contains(Int(identifier)) else { return }
    var (binding, mode) = bindings[Int(identifier)]
    binding.behavior = .press
    onKey?(KeyEvent(kind: .pressed, binding: binding, mode: mode, time: triggeredAt))
  }

  func consume(type: CGEventType, event: CGEvent) -> Bool {
    if event.getIntegerValueField(.eventSourceUserData) == TextDeliveryService.pasteEventTag {
      if type == .keyDown { onPasteReleased?() }
      return false
    }
    guard !isSuspended else { return false }
    if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {
      report(detector.otherInput())
      onUserInteraction?()
      if type == .leftMouseDown { onPointerDown?(event.location) }
      return false
    }

    let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))

    if type == .flagsChanged {
      report(detector.modifiersChanged(keyCode: keyCode, flags: event.flags))
      return false
    }
    if type == .keyUp {
      report(detector.keyUp(keyCode: keyCode))
      return consumedKeyCodes.remove(keyCode) != nil
    }
    guard type == .keyDown else { return false }

    let modifiers = ShortcutModifiers(
      eventFlags: NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue)))
    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
    let (isMatch, events) = detector.keyDown(
      keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat)
    report(events)
    if isMatch {
      consumedKeyCodes.insert(keyCode)
      return true
    }

    // Releasing a shortcut's modifier first leaves its key repeating. That is still the shortcut,
    // so the destination app must not receive it.
    if isRepeat && consumedKeyCodes.contains(keyCode) { return true }
    // A new press means that the release of an earlier, consumed one went unnoticed.
    consumedKeyCodes.remove(keyCode)
    onUserInteraction?()

    let submissionEvent = SubmissionKeyEvent(
      keyCode: keyCode,
      flags: event.flags,
      isRepeat: isRepeat
    )
    if SubmissionObservationLogic.shouldRefreshAfterKey(submissionEvent) {
      onKeyDown?(submissionEvent)
    }
    return false
  }

  fileprivate func enableEventTap() {
    guard let eventTap else { return }
    CGEvent.tapEnable(tap: eventTap, enable: true)
  }

  /// The release may have been missed while the event tap was disabled.
  fileprivate func endPressIfKeyIsUp() {
    guard let trigger = detector.activeTrigger else { return }
    let isDown =
      switch trigger {
      case .combination(let shortcut):
        CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(shortcut.keyCode))
      case .modifier(let key):
        CGEventSource.flagsState(.combinedSessionState).contains(key.flag)
      }
    if !isDown { report(detector.abort()) }
  }

  private func report(_ events: [KeyPressDetector.Event]) {
    let time = ProcessInfo.processInfo.systemUptime
    for event in events {
      holdConfirmation?.cancel()
      holdConfirmation = nil
      if event.kind == .pressed {
        let confirmation = DispatchWorkItem { [weak self] in
          guard let self else { return }
          self.report(self.detector.confirmHold())
        }
        holdConfirmation = confirmation
        DispatchQueue.main.asyncAfter(
          deadline: .now() + KeyPressDetector.holdDelay, execute: confirmation)
      }
      guard let (binding, mode) = bindings.first(where: { $0.binding.trigger == event.trigger })
      else { continue }
      DispatchQueue.main.async { [weak self] in
        self?.onKey?(KeyEvent(kind: event.kind, binding: binding, mode: mode, time: time))
      }
    }
  }

  private func installEventTap() -> Bool {
    guard AXIsProcessTrusted() else { return false }

    var eventMask =
      (CGEventMask(1) << CGEventType.keyDown.rawValue)
      | (CGEventMask(1) << CGEventType.keyUp.rawValue)
      | (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
      | (CGEventMask(1) << CGEventType.rightMouseDown.rawValue)
      | (CGEventMask(1) << CGEventType.otherMouseDown.rawValue)
    if bindings.contains(where: { $0.binding.trigger.modifier != nil }) {
      eventMask |= CGEventMask(1) << CGEventType.flagsChanged.rawValue
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cghidEventTap,
        place: .headInsertEventTap,
        options: .defaultTap,
        eventsOfInterest: eventMask,
        callback: purrrEventTapHandler,
        userInfo: Unmanaged.passUnretained(self).toOpaque()
      ),
      let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    else {
      return false
    }

    eventTap = tap
    eventTapSource = source
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
  }

  private func registerCarbonHotKey(_ shortcut: AppShortcut, id: UInt32) -> Bool {
    var reference: EventHotKeyRef?
    let identifier = EventHotKeyID(signature: signature, id: id)
    let status = RegisterEventHotKey(
      shortcut.keyCode,
      carbonModifiers(shortcut.modifiers),
      identifier,
      GetApplicationEventTarget(),
      0,
      &reference
    )
    guard status == noErr, let reference else { return false }
    hotKeys.append(reference)
    return true
  }

  private func unregisterAll() {
    for reference in hotKeys {
      UnregisterEventHotKey(reference)
    }
    hotKeys.removeAll()
    consumedKeyCodes.removeAll()
    report(detector.abort())

    if let eventTapSource {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), eventTapSource, .commonModes)
    }
    if let eventTap {
      onUserInteraction?()
      CFMachPortInvalidate(eventTap)
    }
    eventTapSource = nil
    eventTap = nil
  }

  private func carbonModifiers(_ modifiers: ShortcutModifiers) -> UInt32 {
    var value: UInt32 = 0
    if modifiers.contains(.command) { value |= UInt32(cmdKey) }
    if modifiers.contains(.control) { value |= UInt32(controlKey) }
    if modifiers.contains(.option) { value |= UInt32(optionKey) }
    if modifiers.contains(.shift) { value |= UInt32(shiftKey) }
    return value
  }
}
