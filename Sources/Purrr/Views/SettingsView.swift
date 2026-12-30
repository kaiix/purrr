import AVFoundation
import AppKit
import SwiftUI

struct SettingsView: View {
  @ObservedObject var settings: AppSettings
  @ObservedObject var model: AppModel
  @ObservedObject var speechModel: SpeechModelStore
  @State private var shortcutError: String?
  @StateObject private var keyRecorder = KeyBindingRecorder()
  @State private var microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
  @State private var accessibilityGranted = false
  @State private var microphones: [Microphone] = []
  @State private var systemDefaultMicrophone: Microphone?
  @FocusState private var modelFieldFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      Picker("Section", selection: $model.settingsTab) {
        Text("General").tag(SettingsTab.general)
        Text("LLM").tag(SettingsTab.llm)
        Text("Prompts").tag(SettingsTab.prompts)
        Text("Vocabulary").tag(SettingsTab.vocabulary)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
      .padding(.top, 10)

      switch model.settingsTab {
      case .general:
        general
      case .llm:
        languageModel
      case .prompts:
        LLMPromptEditorView(
          dictatePrompt: $settings.dictatePrompt, translatePrompt: $settings.translatePrompt,
          dictateInstructions: $settings.dictateInstructions,
          translateInstructions: $settings.translateInstructions,
          vocabulary: model.vocabulary,
          onScreenContextEnabled: settings.onScreenContextEnabled,
          fitsExistingText: settings.fitsExistingText,
          targetLanguage: settings.targetLanguage,
          llmState: llmState, onOpenLLM: { model.settingsTab = .llm })
      case .vocabulary:
        VocabularyView(
          vocabulary: model.vocabulary,
          onScreenContextEnabled: $settings.onScreenContextEnabled,
          editRequest: $model.vocabularyEditRequest,
          suggestionRequest: $model.vocabularySuggestionRequest,
          llmState: llmState,
          onReview: { model.reviewVocabularyEdits() }
        )
      }
    }
    .frame(width: 620, height: height)
    .onAppear(perform: refreshPermissions)
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      refreshPermissions()
    }
    .task {
      while !Task.isCancelled {
        refreshPermissions()
        do {
          try await Task.sleep(for: .seconds(1))
        } catch {
          return
        }
      }
    }
  }

  // Long settings scroll rather than extending the window beyond the current display.
  private var height: CGFloat {
    let preferred: CGFloat =
      switch model.settingsTab {
      case .general: 768
      case .llm: 516
      case .prompts: 720
      case .vocabulary: 630
      }
    return min(preferred, (NSScreen.main?.visibleFrame.height ?? 900) - 64)
  }

  private var general: some View {
    Form {
      Section {
        KeyBindingsRow(
          mode: .dictate, bindings: $settings.dictateBindings, recorder: keyRecorder
        ) { addBinding($0, to: .dictate) }
        KeyBindingsRow(
          mode: .translate, detail: settings.llmEnabled ? nil : "Needs the LLM",
          bindings: $settings.translateBindings, recorder: keyRecorder
        ) { addBinding($0, to: .translate) }
        Picker("Translate into", selection: $settings.targetLanguage) {
          ForEach(TranslationLanguage.allCases) { language in
            Text(language.title).tag(language)
          }
        }
        if let shortcutError {
          StatusLabel(shortcutError, symbol: "exclamationmark.triangle.fill", tint: .red)
            .font(.callout)
        } else if let warning = model.shortcutWarning {
          StatusLabel(warning, symbol: "exclamationmark.triangle.fill", tint: .orange)
            .font(.callout)
        } else if functionKeyHasSystemAction {
          Text("If Fn also opens something else, change “Press 🌐 key to” in Keyboard settings.")
            .foregroundStyle(.secondary)
            .font(.callout)
        }
      } header: {
        Text("Shortcuts")
      } footer: {
        HStack {
          Spacer()
          Button("Restore Defaults") {
            shortcutError = nil
            settings.restoreDefaultBindings()
          }
          .disabled(settings.hasDefaultBindings)
        }
      }

      Section("Audio") {
        microphonePicker
      }

      Section("Speech Recognition") {
        Picker(selection: $settings.speechEngine) {
          ForEach(SpeechEngineKind.allCases) { engine in
            Text(engine.title).tag(engine)
          }
        } label: {
          Text("Engine")
          switch settings.speechEngine {
          case .doubaoIme: Text("Audio is sent to Doubao IME. Needs internet.")
          case .onDevice: Text("Audio stays on this Mac. Works offline.")
          }
        }
        // Everything below the menu configures the chosen engine. Doubao IME has no options.
        if settings.speechEngine == .onDevice { speechModelRow }
      }

      Section("Permissions") {
        permissionRow(
          title: "Microphone",
          detail: microphonePermissionDetail,
          granted: microphoneStatus == .authorized,
          actionTitle: microphoneStatus == .notDetermined ? "Allow" : "Open Settings"
        ) {
          handleMicrophonePermission()
        }
        permissionRow(
          title: "Accessibility",
          detail: "Needed to insert text, use shortcuts, and see your edits.",
          granted: accessibilityGranted,
          actionTitle: "Allow"
        ) {
          model.requestAccessibilityPermission()
        }
      }

      Section("Privacy") {
        HStack {
          Text("History stays on this Mac for 24 hours.")
            .foregroundStyle(.secondary)
          Spacer()
          Button("Open History") {
            model.showHistory()
          }
        }
      }
    }
    .formStyle(.grouped)
    .onAppear {
      keyRecorder.onActiveChange = { [weak model] active in
        if active { shortcutError = nil }
        model?.setShortcutsSuspended(active)
      }
    }
    .onDisappear { keyRecorder.stop() }
  }

  private var microphonePicker: some View {
    let missing = settings.microphone.flatMap { choice in
      microphones.contains { $0.id == choice.id } ? nil : choice
    }
    let defaultName = systemDefaultMicrophone?.name
    return Picker(
      selection: Binding(
        get: { settings.microphone?.id },
        set: { id in
          guard id != settings.microphone?.id else { return }
          settings.microphone = microphones.first { $0.id == id }
        })
    ) {
      Text(defaultName.map { "System Default (\($0))" } ?? "System Default").tag(String?.none)
      Divider()
      ForEach(microphones) { microphone in
        Text(microphone.name).tag(Optional(microphone.id))
      }
      if let missing {
        Text(missing.name).tag(Optional(missing.id))
      }
    } label: {
      Text("Microphone")
      if missing != nil {
        Text("Not connected. Using \(defaultName ?? "the system default") for now.")
      }
    }
  }

  private var speechModelRow: some View {
    HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text("Model")
        Text("Chinese and English")
          .font(.caption)
          .foregroundStyle(.secondary)
        switch speechModel.status {
        case .notDownloaded:
          StatusLabel(
            "Download it to start dictating.", symbol: "exclamationmark.circle.fill", tint: .orange
          )
          .font(.callout)
        case .failed(let message):
          StatusLabel(message, symbol: "xmark.circle.fill", tint: .red)
            .font(.callout)
            .lineLimit(3)
        case .downloading, .ready:
          EmptyView()
        }
      }
      Spacer()
      switch speechModel.status {
      case .notDownloaded:
        let size = Int64(speechModel.release.byteCount).formatted(.byteCount(style: .file))
        Button("Download (\(size))") { speechModel.download() }
      case .failed:
        Button("Try Again") { speechModel.download() }
      case .downloading(let progress):
        ProgressView(value: progress)
          .frame(width: 120)
          .accessibilityLabel("Downloading the speech model")
        Button("Cancel") { speechModel.cancelDownload() }
      case .ready:
        Text("Downloaded")
          .foregroundStyle(.secondary)
        Button("Remove") { speechModel.remove() }
      }
    }
  }

  private var functionKeyHasSystemAction: Bool {
    // 0 is "Do Nothing". macOS leaves the value unset until the user chooses an action.
    let action = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType")
    guard action as? Int != 0 else { return false }
    return (settings.dictateBindings + settings.translateBindings).contains {
      $0.trigger == .modifier(.function)
    }
  }

  private func addBinding(_ trigger: KeyTrigger, to mode: SessionMode) {
    let binding = KeyBinding(trigger: trigger, behavior: trigger.defaultBehavior)
    shortcutError = settings.addBinding(binding, to: mode).map {
      "\(binding.trigger.displayName) is already used for \($0.title)."
    }
  }

  private var languageModel: some View {
    Form {
      Section {
        Toggle("Polish and translate with an LLM", isOn: $settings.llmEnabled)
        if llmState == .needsSetup {
          StatusLabel("Finish setup below.", symbol: "exclamationmark.circle.fill", tint: .orange)
            .font(.callout)
        }
        Toggle(isOn: $settings.fitsExistingText) {
          Text("Fit text into what’s already there")
          Text("Sends up to 300 characters around the cursor to your LLM.")
        }
        .disabled(!settings.llmEnabled)
      }

      Section("OpenAI-compatible API") {
        VStack(alignment: .leading, spacing: 6) {
          Text("Base URL")
            .font(.subheadline.weight(.medium))
          TextField(
            text: $settings.baseURL,
            prompt: Text("https://api.openai.com/v1")
          ) {
            EmptyView()
          }
          .labelsHidden()
          .textFieldStyle(.roundedBorder)
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, alignment: .leading)
        }

        VStack(alignment: .leading, spacing: 6) {
          Text("API key")
            .font(.subheadline.weight(.medium))
          APIKeyField(key: $settings.apiKey)
        }

        VStack(alignment: .leading, spacing: 6) {
          Text("Model")
            .font(.subheadline.weight(.medium))
          HStack(spacing: 8) {
            if model.availableLLMModels.isEmpty {
              TextField("Model", text: $settings.model, prompt: Text("Type a model name"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .focused($modelFieldFocused)
              // Nothing to load from an API that has no list, until its URL or key changes.
              if model.modelListStatus != .unavailable {
                Button("Load Models") { model.refreshLLMModels() }
                  .disabled(!settings.hasLLMCredentials || model.modelListStatus == .loading)
              }
            } else {
              ModelComboBox(
                model: $settings.model, models: model.availableLLMModels,
                placeholder: "Type or choose a model name", takesFocus: modelFieldFocused)
              Button {
                model.refreshLLMModels()
              } label: {
                Image(systemName: "arrow.clockwise")
              }
              .help("Refresh models")
              .accessibilityLabel("Refresh models")
              .disabled(!settings.hasLLMCredentials || model.modelListStatus == .loading)
            }
          }
        }

        Picker("Reasoning effort", selection: $settings.reasoningEffort) {
          Text(ReasoningEffort.default.title).tag(ReasoningEffort.default)
          Divider()
          ForEach(ReasoningEffort.allCases.filter { $0 != .default }) { effort in
            Text(effort.title).tag(effort)
          }
        }

        HStack {
          apiStatus
            .font(.callout)
          Spacer()
          Button("Test Connection") {
            model.testLLMConnection()
          }
          .disabled(!settings.isLLMConfigured || model.connectionTestStatus == .testing)
        }
      }
    }
    .formStyle(.grouped)
    .task {
      guard settings.hasLLMCredentials, model.modelListStatus == .idle else { return }
      model.refreshLLMModels()
    }
    .onChange(of: settings.baseURL) { _, _ in
      model.invalidateLLMModels()
    }
    .onChange(of: settings.apiKey) { _, _ in
      model.invalidateLLMModels()
    }
    .onChange(of: settings.model) { _, _ in
      model.invalidateLLMConnectionTest()
    }
    .onChange(of: settings.reasoningEffort) { _, _ in
      model.invalidateLLMConnectionTest()
    }
  }

  private var llmState: LLMState {
    if !settings.llmEnabled { return .off }
    return settings.isLLMConfigured ? .ready : .needsSetup
  }

  // One status line: the connection test once it has run, otherwise trouble listing models.
  @ViewBuilder
  private var apiStatus: some View {
    switch (model.connectionTestStatus, model.modelListStatus) {
    case (.testing, _):
      ProgressView().controlSize(.small)
    case (.succeeded, _):
      StatusLabel("Connected", symbol: "checkmark.circle.fill", tint: .green)
    case (.failed(let message), _):
      StatusLabel(message, symbol: "xmark.circle.fill", tint: .red)
        .lineLimit(3)
    case (.idle, .failed(let message)):
      StatusLabel(message, symbol: "exclamationmark.circle.fill", tint: .orange)
        .lineLimit(3)
    case (.idle, .unavailable):
      Text("This API doesn’t list models.")
        .foregroundStyle(.secondary)
    case (.idle, .loading):
      HStack(spacing: 6) {
        ProgressView().controlSize(.small)
        Text("Loading models…")
          .foregroundStyle(.secondary)
      }
    case (.idle, .idle), (.idle, .loaded):
      EmptyView()
    }
  }

  @ViewBuilder
  private func permissionRow(
    title: String,
    detail: String? = nil,
    granted: Bool,
    actionTitle: String,
    action: @escaping () -> Void
  ) -> some View {
    HStack {
      Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
        .foregroundStyle(granted ? .green : .orange)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(title)
        if !granted, let detail {
          Text(detail)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      Spacer()
      if granted {
        Text("Allowed")
          .foregroundStyle(.secondary)
      } else {
        Button(actionTitle, action: action)
      }
    }
  }

  private func openPrivacyPane(_ anchor: String) {
    guard
      let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)"
      )
    else { return }
    NSWorkspace.shared.open(url)
  }

  private var microphonePermissionDetail: String? {
    switch microphoneStatus {
    case .notDetermined:
      "Needed to record."
    case .denied:
      "Turned off in System Settings."
    case .restricted:
      "Restricted on this Mac."
    case .authorized:
      nil
    @unknown default:
      "Needed to record."
    }
  }

  private func handleMicrophonePermission() {
    guard microphoneStatus == .notDetermined else {
      openPrivacyPane("Privacy_Microphone")
      return
    }

    Task { @MainActor in
      _ = await AudioRecorder.requestPermission()
      refreshPermissions()
    }
  }

  private func refreshPermissions() {
    let hadAccessibilityPermission = accessibilityGranted
    microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    accessibilityGranted = AXIsProcessTrusted()
    microphones = Microphone.connected
    systemDefaultMicrophone = Microphone.systemDefault
    if !hadAccessibilityPermission && accessibilityGranted {
      model.refreshGlobalShortcuts()
    }
  }
}

/// Hidden until the user asks to see it, and hidden again whenever the field goes away.
struct APIKeyField: View {
  @Binding var key: String
  @State private var isRevealed = false
  @FocusState private var focus: Bool?

  var body: some View {
    HStack(spacing: 8) {
      Group {
        if isRevealed {
          TextField("API key", text: $key, prompt: prompt)
            .autocorrectionDisabled()
            .focused($focus, equals: true)
        } else {
          SecureField("API key", text: $key, prompt: prompt)
            .focused($focus, equals: false)
        }
      }
      .labelsHidden()
      .textFieldStyle(.roundedBorder)
      .frame(maxWidth: .infinity, alignment: .leading)

      Button {
        let wasEditing = focus != nil
        isRevealed.toggle()
        // The two fields are separate views, so typing has to be handed over.
        if wasEditing { focus = isRevealed }
      } label: {
        Image(systemName: isRevealed ? "eye.slash" : "eye")
          .foregroundStyle(.secondary)
          .frame(width: 24, height: 20)
          .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .help(isRevealed ? "Hide API key" : "Show API key")
      .accessibilityLabel(isRevealed ? "Hide API key" : "Show API key")
    }
    .onDisappear { isRevealed = false }
  }

  private var prompt: Text { Text("Enter API key") }
}

enum LLMState {
  case off, needsSetup, ready
}

extension View {
  // Grouped-form footers otherwise wrap their second line toward the trailing edge. SwiftPM links
  // Purrr against its deployment target, and in that older form style they also use body text and
  // start 10 points left of the rows above.
  func settingsFooter() -> some View {
    font(.subheadline)
      .foregroundStyle(.secondary)
      .padding(.leading, 10)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}
