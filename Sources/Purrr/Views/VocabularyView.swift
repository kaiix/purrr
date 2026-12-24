import SwiftUI

struct VocabularyView: View {
  private enum Page: Identifiable {
    case words
    case review
    var id: Self { self }
  }

  @ObservedObject var vocabulary: VocabularyStore
  var llmAvailable: Bool
  var onReview: () -> Void
  @Binding private var editRequest: UUID?
  @Binding private var suggestionRequest: String?
  @State private var page: Page = .words
  @State private var editingWordID: UUID?
  @State private var reviewingCandidateID: String?
  @State private var newTerm = ""
  @State private var errorMessage: String?

  init(
    vocabulary: VocabularyStore, editRequest: Binding<UUID?> = .constant(nil),
    suggestionRequest: Binding<String?> = .constant(nil),
    llmAvailable: Bool = false, onReview: @escaping () -> Void = {}
  ) {
    self.vocabulary = vocabulary
    self.llmAvailable = llmAvailable
    self.onReview = onReview
    _editRequest = editRequest
    _suggestionRequest = suggestionRequest
  }

  var body: some View {
    ScrollViewReader { reader in
      Form {
        Section {
          Toggle(
            isOn: Binding(
              get: { vocabulary.collectsEdits },
              set: { enabled in perform { try vocabulary.setCollectsEdits(enabled) } }
            )
          ) {
            Text("Use vocabulary")
            if !vocabulary.collectsEdits || llmAvailable {
              Text(
                vocabulary.collectsEdits
                  ? "Learns names and terms from your edits and fixes their spelling. Words are sent to your LLM."
                  : "Nothing is learned or corrected. Saved words are kept."
              )
            }
          }
          if vocabulary.collectsEdits && !llmAvailable {
            Label(
              "Requires an enabled, configured LLM.", systemImage: "exclamationmark.circle.fill"
            )
            .font(.callout)
            .foregroundStyle(.orange)
          }
          if let message = vocabulary.storageError ?? errorMessage ?? vocabulary.reviewError {
            Label(message, systemImage: "exclamationmark.triangle.fill")
              .font(.callout)
              .foregroundStyle(.red)
          }
        }

        if page == .words {
          words
        } else {
          suggestions
        }
      }
      .formStyle(.grouped)
      .onAppear {
        if let editingWordID { reader.scrollTo(editingWordID, anchor: .center) }
        if let reviewingCandidateID { reader.scrollTo(reviewingCandidateID, anchor: .center) }
      }
      .onChange(of: editingWordID) { _, id in
        if let id { reader.scrollTo(id, anchor: .center) }
      }
      .onChange(of: reviewingCandidateID) { _, id in
        if let id { reader.scrollTo(id, anchor: .center) }
      }
    }
    .onChange(of: editRequest, initial: true) { _, id in
      guard let id else { return }
      editingWordID = id
      page = .words
      editRequest = nil
    }
    .onChange(of: suggestionRequest, initial: true) { _, id in
      guard let id else { return }
      page = .review
      reviewingCandidateID = id
      suggestionRequest = nil
    }
  }

  private var pagePicker: some View {
    Picker("Vocabulary", selection: $page) {
      Text("Words").tag(Page.words)
      suggestionsLabel.tag(Page.review)
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .fixedSize()
  }

  // A numbered symbol reads as a badge inside the native segmented control.
  private var suggestionsLabel: Text {
    let count = vocabulary.candidates.count
    switch count {
    case 0: return Text("Suggestions")
    case 1...50: return Text("Suggestions \(Image(systemName: "\(count).circle.fill"))")
    default: return Text("Suggestions (\(count))")
    }
  }

  private var words: some View {
    Section {
      HStack(spacing: 8) {
        TextField("New word", text: $newTerm, prompt: Text("Add a name or term"))
          .labelsHidden()
          .textFieldStyle(.roundedBorder)
          .onSubmit(addWord)
        Button("Add", action: addWord)
          .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      ForEach(vocabulary.words) { word in
        VocabularyWordRow(word: word, vocabulary: vocabulary, editingWordID: $editingWordID)
          .id(word.id)
      }
    } header: {
      pagePicker
    } footer: {
      Text("Words stay until you delete them. They aren’t synced to Doubao IME.")
        .settingsFooter()
    }
  }

  @ViewBuilder
  private var suggestions: some View {
    let unchecked = vocabulary.unreviewedCandidates.count
    let showsCheck = unchecked > 0 || vocabulary.isReviewing
    if showsCheck {
      Section {
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: 3) {
            Text("^[\(unchecked) older edit](inflect: true) not checked")
            Text("Sends short before/after snippets to your LLM.")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer()
          if vocabulary.isReviewing {
            ProgressView().controlSize(.small)
          }
          Button("Check", action: onReview)
            .disabled(!llmAvailable || vocabulary.isReviewing || unchecked == 0)
        }
      } header: {
        pagePicker
      }
    }

    Section {
      if vocabulary.candidates.isEmpty {
        Text(
          vocabulary.collectsEdits
            ? "No suggestions. When an edit might be a name, it waits here for you to confirm, for up to 24 hours."
            : "Vocabulary is off."
        )
        .foregroundStyle(.secondary)
      } else {
        ForEach(vocabulary.candidates) { candidate in
          VocabularyCandidateRow(
            candidate: candidate, vocabulary: vocabulary,
            focusRequested: reviewingCandidateID == candidate.id
          )
          .id(candidate.id)
        }
      }
    } header: {
      if !showsCheck { pagePicker }
    } footer: {
      if !vocabulary.candidates.isEmpty {
        Text("Suggestions need your confirmation and expire with their history after 24 hours.")
          .settingsFooter()
      }
    }
  }

  private func addWord() {
    perform {
      try vocabulary.add(newTerm)
      newTerm = ""
    }
  }

  private func perform(_ operation: () throws -> Void) {
    do {
      try operation()
      errorMessage = nil
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

private struct VocabularyWordRow: View {
  let word: VocabularyWord
  @ObservedObject var vocabulary: VocabularyStore
  @Binding var editingWordID: UUID?
  @State private var editedTerm = ""
  @State private var editedMishearings = ""
  @State private var errorMessage: String?
  @FocusState private var termIsFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if editingWordID == word.id {
        HStack(spacing: 8) {
          TextField("Word", text: $editedTerm)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .focused($termIsFocused)
            .onAppear { termIsFocused = true }
            .onSubmit(save)
            .accessibilityLabel("Edit \(word.term)")
          Button("Save", action: save)
          Button("Cancel") {
            editingWordID = nil
            errorMessage = nil
          }
        }
        .frame(minHeight: 22)
        TextField(
          "Heard as", text: $editedMishearings,
          prompt: Text("Heard as (optional, comma-separated)")
        )
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .font(.callout)
        .onSubmit(save)
        .accessibilityLabel("Heard as for \(word.term)")
      } else {
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
              Text(word.term)
              if isUnchecked {
                Text("Not checked · not used yet")
                  .font(.caption)
                  .foregroundStyle(.orange)
                  .help("Edit and save this word to start using it.")
              }
            }
            if !word.mishearings.isEmpty {
              Text("Heard as: \(word.mishearings.joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            }
          }
          Spacer()
          Group {
            Button(action: startEditing) {
              Image(systemName: "pencil")
            }
            .help("Edit")
            .accessibilityLabel("Edit \(word.term)")
            Button(role: .destructive) {
              perform { try vocabulary.delete(word) }
            } label: {
              Image(systemName: "trash")
            }
            .help("Delete")
            .accessibilityLabel("Delete \(word.term)")
          }
          .foregroundStyle(.secondary)
        }
        .frame(minHeight: 22)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
          startEditing()
        }
      }
      if let errorMessage {
        Text(errorMessage).font(.callout).foregroundStyle(.red)
      }
    }
    .buttonStyle(.borderless)
    .onChange(of: editingWordID, initial: true) { _, id in
      if id == word.id {
        editedTerm = word.term
        editedMishearings = word.mishearings.joined(separator: ", ")
        errorMessage = nil
      }
    }
  }

  // Unchecked auto-added words are kept out of requests until the user saves them.
  private var isUnchecked: Bool {
    word.source == .autoAdded && word.reviewedByLLM != true
  }

  private func startEditing() {
    editedTerm = word.term
    editedMishearings = word.mishearings.joined(separator: ", ")
    editingWordID = word.id
  }

  private func save() {
    perform {
      try vocabulary.update(
        word, term: editedTerm, mishearings: VocabularyStore.parseMishearings(editedMishearings))
      editingWordID = nil
    }
  }

  private func perform(_ operation: () throws -> Void) {
    do {
      try operation()
      errorMessage = nil
    } catch { errorMessage = error.localizedDescription }
  }
}

private struct VocabularyCandidateRow: View {
  let candidate: VocabularyCandidate
  @ObservedObject var vocabulary: VocabularyStore
  @State private var term: String
  @State private var errorMessage: String?
  @State private var showsContext = false
  var focusRequested: Bool
  @FocusState private var termIsFocused: Bool

  init(
    candidate: VocabularyCandidate, vocabulary: VocabularyStore, focusRequested: Bool = false
  ) {
    self.candidate = candidate
    self.vocabulary = vocabulary
    self.focusRequested = focusRequested
    _term = State(initialValue: candidate.correctedTerm)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if !candidate.isSemanticallyReviewed {
        Text("Possible name — needs confirmation")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      HStack(spacing: 8) {
        TextField("Word", text: $term)
          .labelsHidden()
          .textFieldStyle(.roundedBorder)
          .accessibilityLabel("Suggested word")
          .focused($termIsFocused)
          .onAppear { if focusRequested { termIsFocused = true } }
          .onChange(of: focusRequested) { _, requested in
            if requested { termIsFocused = true }
          }
        Button("Add") {
          perform { try vocabulary.confirm(candidate, term: term) }
        }
        .disabled(term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button("Dismiss") {
          perform { try vocabulary.dismiss(candidate) }
        }
      }
      DisclosureGroup(isExpanded: $showsContext) {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 4) {
          GridRow {
            Text("Before").foregroundStyle(.secondary)
            Text(candidate.originalContext)
          }
          GridRow {
            Text("After").foregroundStyle(.secondary)
            Text(candidate.correctedContext)
          }
        }
        .font(.callout)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
      } label: {
        Text("Was “\(candidate.originalTerm)”")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      if let errorMessage {
        Text(errorMessage).font(.callout).foregroundStyle(.red)
      }
    }
  }

  private func perform(_ operation: () throws -> Void) {
    do {
      try operation()
      errorMessage = nil
    } catch { errorMessage = error.localizedDescription }
  }
}
