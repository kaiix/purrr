import SwiftUI

struct LLMPromptEditorView: View {
  @Binding var dictatePrompt: String
  @Binding var translatePrompt: String
  @Binding var dictateInstructions: [AdditionalInstruction]
  @Binding var translateInstructions: [AdditionalInstruction]
  @ObservedObject var vocabulary: VocabularyStore
  let targetLanguage: TranslationLanguage
  let llmState: LLMState
  let onOpenLLM: () -> Void
  @State private var mode: SessionMode = .dictate
  @State private var showsRules = false
  @State private var showsPreview = false

  private var llmAvailable: Bool { llmState == .ready }

  var body: some View {
    // Read the bound values here so sheets never capture an earlier instruction list.
    let currentPreview = preview
    Form {
      if !llmAvailable {
        Section {
          HStack {
            Label(
              llmState == .off
                ? "The LLM is off. Prompts are saved but not used."
                : "The LLM isn’t set up. Prompts are saved but not used.",
              systemImage: "exclamationmark.circle.fill"
            )
            .foregroundStyle(.orange)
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
          Text(promptHelp).settingsFooter()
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
          showsRules = true
        }
      }

      // The whole request, so it sits apart from the parts that make it up.
      Section {
        detailRow(
          "Full prompt",
          detail: "The prompt, instructions and vocabulary together, for a sample sentence.",
          action: "View Prompt"
        ) {
          showsPreview = true
        }
      }
    }
    .formStyle(.grouped)
    .background(FormScrollIndicators())
    .sheet(isPresented: $showsRules) {
      PromptDetailsView(
        mode: mode, prompt: currentPreview, rulesOnly: true, llmAvailable: llmAvailable,
        includeMishearingRules: !vocabulary.processingMishearings.isEmpty)
    }
    .sheet(isPresented: $showsPreview) {
      PromptDetailsView(
        mode: mode, prompt: currentPreview, rulesOnly: false, llmAvailable: llmAvailable,
        includeMishearingRules: !vocabulary.processingMishearings.isEmpty)
    }
  }

  private func detailRow(
    _ title: String, detail: String, action: String, perform: @escaping () -> Void
  ) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text(title)
        Text(detail)
          .font(.caption)
          .foregroundStyle(.secondary)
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

  private var promptHelp: String {
    if mode == .translate {
      if translatePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return
          "Empty: translate into the selected language and apply enabled additional instructions."
      }
      return "{{target_language}} becomes \(targetLanguage.title), set in General."
    }
    if dictatePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return
        "Empty: apply only enabled additional instructions and vocabulary corrections. With neither, return the raw transcript."
    }
    return "Spoken questions and commands are polished, not answered."
  }

  private var vocabularyStatus: String {
    if !vocabulary.collectsEdits { return "Off. No words or rules are sent." }
    let count = vocabulary.processingTerms.count
    return count == 0
      ? "No saved words yet. Rules are added once there are some."
      : "\(count) \(count == 1 ? "saved word" : "saved words"), with rules for using their spellings."
  }

  private var preview: TextProcessingPrompt? {
    let configuration = LLMConfiguration(
      baseURL: "", apiKey: "", model: "",
      dictatePrompt: dictatePrompt, translatePrompt: translatePrompt,
      vocabulary: llmAvailable ? vocabulary.processingTerms : [],
      vocabularyMishearings: llmAvailable ? vocabulary.processingMishearings : [:],
      dictateInstructions: dictateInstructions, translateInstructions: translateInstructions)
    return try? TextProcessingPrompt.make(
      mode: mode, transcript: "Please open the AllDay app on my Mac.",
      configuration: configuration, targetLanguage: targetLanguage)
  }
}

private struct PromptDetailsView: View {
  let mode: SessionMode
  let prompt: TextProcessingPrompt?
  let rulesOnly: Bool
  let llmAvailable: Bool
  let includeMishearingRules: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(rulesOnly ? "Vocabulary Rules" : "Full \(mode.title) Prompt")
        .font(.title2.weight(.semibold))
      Text(
        rulesOnly
          ? "Built-in rules, added when vocabulary is on and there are saved words."
          : "A sample sentence with your current prompt, enabled instructions and saved words. Nothing is sent, and credentials are not shown."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      if !rulesOnly && !llmAvailable {
        Label(
          "The LLM is off or not configured. No live request will be sent.",
          systemImage: "info.circle"
        )
        .font(.callout)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if rulesOnly {
            block(
              "\(mode.title) rules",
              TextProcessingPrompt.instructionsForVocabulary(
                mode: mode, includeMishearings: includeMishearingRules))
          } else if let prompt {
            if prompt.isPassthrough {
              Text("This configuration returns raw text without an LLM request.")
                .font(.callout)
            }
            block("System instructions", prompt.systemInstructions)
            block("Input data", formattedInput(prompt.userPayload))
          } else {
            Text("Couldn’t build the preview. Close it and try again.")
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

  private func formattedInput(_ input: String) -> String {
    guard let value = try? JSONSerialization.jsonObject(with: Data(input.utf8)),
      let data = try? JSONSerialization.data(
        withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
    else { return input }
    return String(decoding: data, as: UTF8.self)
  }
}
