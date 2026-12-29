import SwiftUI

struct LLMPromptEditorView: View {
  @Binding var dictatePrompt: String
  @Binding var translatePrompt: String
  @Binding var dictateInstructions: [AdditionalInstruction]
  @Binding var translateInstructions: [AdditionalInstruction]
  @ObservedObject var vocabulary: VocabularyStore
  let onScreenContextEnabled: Bool
  let fitsExistingText: Bool
  let targetLanguage: TranslationLanguage
  let llmState: LLMState
  let onOpenLLM: () -> Void
  @State private var mode: SessionMode = .dictate
  @State private var activeSheet: PromptDetailsView.Kind?

  private var llmAvailable: Bool { llmState == .ready }

  var body: some View {
    // Read the bound values here so sheets never capture an earlier instruction list.
    let currentPreview = preview
    Form {
      if !llmAvailable {
        Section {
          HStack {
            StatusLabel(
              llmState == .off
                ? "Prompts aren’t used while the LLM is off."
                : "Prompts aren’t used until the LLM is set up.",
              symbol: "exclamationmark.circle.fill", tint: .orange
            )
            Spacer()
            Button("Open LLM", action: onOpenLLM)
          }
        }
      }

      Section {
        TextEditor(text: activePrompt)
          .font(.system(size: 12.5))
          .frame(height: 132)
          .scrollContentBackground(.hidden)
          .padding(6)
          .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
          .overlay {
            RoundedRectangle(cornerRadius: 6)
              .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
          }
          .accessibilityLabel("\(mode.title) prompt template")
      } header: {
        // The mode heads the page; every section below belongs to it.
        VStack(alignment: .leading, spacing: 14) {
          Picker("Mode", selection: $mode) {
            ForEach(SessionMode.allCases) { mode in Text(mode.title).tag(mode) }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .fixedSize()
          Text("Prompt")
        }
      } footer: {
        HStack(alignment: .firstTextBaseline) {
          if let emptyPromptNote {
            Text(emptyPromptNote).settingsFooter()
          } else {
            Spacer()
          }
          Button("Restore Default") { activePrompt.wrappedValue = defaultPrompt }
            .disabled(activePrompt.wrappedValue == defaultPrompt)
        }
      }

      AdditionalInstructionsView(
        instructions: mode == .dictate ? $dictateInstructions : $translateInstructions
      )
      .id(mode)

      Section("Also sent") {
        detailRow("Vocabulary", detail: vocabularyStatus, action: "View Rules") {
          activeSheet = .vocabularyRules
        }
        detailRow("On-screen context", detail: onScreenContextStatus, action: "View Rules") {
          activeSheet = .guessRules
        }
        detailRow(
          "Text around the cursor",
          detail: fitsExistingText ? "When the paragraph isn’t empty" : "Off", action: "View Rules"
        ) {
          activeSheet = .insertionRules
        }
      }

      // The whole request, so it sits apart from the parts that make it up.
      Section {
        detailRow("Full prompt", action: "View Prompt") { activeSheet = .fullPrompt }
      }
    }
    .formStyle(.grouped)
    .background(FormScrollIndicators())
    .sheet(item: $activeSheet) { kind in
      PromptDetailsView(
        mode: mode, targetLanguage: targetLanguage, prompt: currentPreview, kind: kind,
        includeMishearingRules: kind != .guessRules
          && !vocabulary.processingMishearings.isEmpty)
    }
  }

  private func detailRow(
    _ title: String, detail: String? = nil, action: String, perform: @escaping () -> Void
  ) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text(title)
        if let detail {
          Text(detail)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      Spacer()
      Button(action, action: perform)
    }
  }

  private var activePrompt: Binding<String> {
    mode == .dictate ? $dictatePrompt : $translatePrompt
  }

  private var defaultPrompt: String {
    mode == .dictate ? AppSettings.defaultDictatePrompt : AppSettings.defaultTranslatePrompt
  }

  // Clearing the prompt changes what Purrr does, so that case alone is explained.
  private var emptyPromptNote: String? {
    guard activePrompt.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return mode == .dictate
      ? "Empty: only the instructions and vocabulary below are used."
      : "Empty: still translates, using the instructions and vocabulary below."
  }

  private var vocabularyStatus: String {
    if !vocabulary.collectsEdits { return "Off" }
    let count = vocabulary.processingTerms.count
    return count == 0 ? "No saved words" : "\(count) \(count == 1 ? "saved word" : "saved words")"
  }

  private var onScreenContextStatus: String {
    onScreenContextEnabled ? "Matching terms only" : "Off"
  }

  private var preview: TextProcessingPrompt? {
    let configuration = LLMConfiguration(
      baseURL: "", apiKey: "", model: "",
      dictatePrompt: dictatePrompt, translatePrompt: translatePrompt,
      vocabulary: llmAvailable ? vocabulary.processingTerms : [],
      vocabularyMishearings: llmAvailable ? vocabulary.processingMishearings : [:],
      contextTerms: llmAvailable && onScreenContextEnabled
        ? [ContextTerm(heard: "AllDay app", guess: "AllDayApp.swift")] : [],
      insertionPoint: llmAvailable && fitsExistingText
        ? InsertionPoint(before: "Thanks for waiting.", after: "") : nil,
      dictateInstructions: dictateInstructions, translateInstructions: translateInstructions)
    return try? TextProcessingPrompt.make(
      mode: mode, transcript: "Please open the AllDay app on my Mac.",
      configuration: configuration, targetLanguage: targetLanguage)
  }
}

private struct PromptDetailsView: View {
  enum Kind: Identifiable {
    case vocabularyRules
    case guessRules
    case insertionRules
    case fullPrompt

    var id: Self { self }
  }

  let mode: SessionMode
  let targetLanguage: TranslationLanguage
  let prompt: TextProcessingPrompt?
  let kind: Kind
  let includeMishearingRules: Bool
  @Environment(\.dismiss) private var dismiss

  private var title: String {
    switch kind {
    case .vocabularyRules: "Vocabulary Rules"
    case .guessRules: "On-Screen Context Rules"
    case .insertionRules: "Text Around the Cursor Rules"
    case .fullPrompt: "Full \(mode.title) Prompt"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(title)
        .font(.title2.weight(.semibold))
      if kind == .fullPrompt {
        Text("Shown with a sample sentence.")
          .font(.callout)
          .foregroundStyle(.secondary)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          switch kind {
          case .vocabularyRules:
            block(
              "\(mode.title) rules",
              TextProcessingPrompt.instructionsForVocabulary(
                mode: mode, includeMishearings: includeMishearingRules))
          case .guessRules:
            block(
              "\(mode.title) rules",
              TextProcessingPrompt.instructionsForGuesses(
                mode: mode, targetLanguage: targetLanguage))
          case .insertionRules:
            block("\(mode.title) rules", TextProcessingPrompt.insertionRules)
          case .fullPrompt:
            if let prompt {
              if prompt.isPassthrough {
                Text("This configuration returns raw text without an LLM request.")
                  .font(.callout)
              }
              block("System instructions", prompt.systemInstructions)
              block("Input data", prompt.userPayload)
            } else {
              Text("Couldn’t build the preview. Close it and try again.")
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .defaultScrollAnchor(.top)
      HStack {
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }
    .padding(20)
    .frame(width: 620, height: 560)
  }

  private func block(_ title: String, _ content: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.headline)
      Text(content)
        .font(.system(size: 12.5, design: .monospaced))
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
