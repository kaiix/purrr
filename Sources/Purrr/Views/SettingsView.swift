import AVFoundation
import AppKit
import SwiftUI

struct SettingsView: View {
  @ObservedObject var settings: AppSettings
  @ObservedObject var model: AppModel
  @State private var shortcutError: String?
  @StateObject private var keyRecorder = KeyBindingRecorder()
  @State private var microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
  @State private var accessibilityGranted = false
  @State private var microphones: [Microphone] = []
  @State private var systemDefaultMicrophone: Microphone?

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
          vocabulary: model.vocabulary, targetLanguage: settings.targetLanguage,
          llmState: llmState, onOpenLLM: { model.settingsTab = .llm })
      case .vocabulary:
        VocabularyView(
          vocabulary: model.vocabulary, editRequest: $model.vocabularyEditRequest,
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
      case .general: 592
      case .llm: 500
      case .prompts: 708
      case .vocabulary: 590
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
        HStack(alignment: .firstTextBaseline) {
          Text("Press to start and finish, or hold to speak. Esc cancels.")
            .settingsFooter()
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
          Text("Audio is sent to Doubao IME.\nHistory stays on this Mac for 24 hours.")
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
        Toggle(isOn: $settings.llmEnabled) {
          Text("Polish and translate with an LLM")
          switch llmState {
          case .off: Text("Dictate inserts the raw transcript. Translate is off.")
          case .ready: Text("Dictate is polished and Translate is available.")
          case .needsSetup: EmptyView()
          }
        }
        if llmState == .needsSetup {
          StatusLabel("Finish setup below.", symbol: "exclamationmark.circle.fill", tint: .orange)
            .font(.callout)
        }
      }

      Section {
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
            TextField(
              text: $settings.model,
              prompt: Text("Type or choose a model name")
            ) {
              EmptyView()
            }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .frame(maxWidth: .infinity, alignment: .leading)

            if !model.availableLLMModels.isEmpty {
              Menu {
                Picker("Loaded models", selection: $settings.model) {
                  ForEach(model.availableLLMModels, id: \.self) { modelID in
                    Text(modelID).tag(modelID)
                  }
                }
                .pickerStyle(.inline)
                .labelsHidden()
              } label: {
                Image(systemName: "chevron.up.chevron.down")
              }
              .menuStyle(.borderlessButton)
              .menuIndicator(.hidden)
              .fixedSize()
              .help("Choose a loaded model")
              .accessibilityLabel("Choose a loaded model")
            }

            Group {
              if model.availableLLMModels.isEmpty {
                Button("Load Models") { model.refreshLLMModels() }
              } else {
                Button {
                  model.refreshLLMModels()
                } label: {
                  Image(systemName: "arrow.clockwise")
                }
                .help("Refresh models")
                .accessibilityLabel("Refresh models")
              }
            }
            .disabled(!settings.hasLLMCredentials || model.modelListStatus == .loading)
          }
        }

        Picker(selection: $settings.reasoningEffort) {
          Text(ReasoningEffort.default.title).tag(ReasoningEffort.default)
          Divider()
          ForEach(ReasoningEffort.allCases.filter { $0 != .default }) { effort in
            Text(effort.title).tag(effort)
          }
        } label: {
          Text("Reasoning effort")
          Text("Higher effort is slower. Default lets the provider decide.")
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
      } header: {
        Text("OpenAI-compatible API")
      } footer: {
        Text("Text goes to this API only while the LLM is on.")
          .settingsFooter()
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

  // One status line: the connection test once it has run, otherwise the model list.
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
      // Many OpenAI-compatible APIs cannot list models; a typed name still works.
      VStack(alignment: .leading, spacing: 2) {
        StatusLabel(message, symbol: "exclamationmark.circle.fill", tint: .orange)
          .lineLimit(3)
        Text("You can still type the model name.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    case (.idle, .idle):
      Text("Add a base URL and API key to load models.")
        .foregroundStyle(.secondary)
    case (.idle, .loading):
      HStack(spacing: 6) {
        ProgressView().controlSize(.small)
        Text("Loading models…")
          .foregroundStyle(.secondary)
      }
    case (.idle, .loaded):
      Text("^[\(model.availableLLMModels.count) model](inflect: true)")
        .foregroundStyle(.secondary)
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
