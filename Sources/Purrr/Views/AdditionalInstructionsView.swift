import SwiftUI

struct AdditionalInstructionsView: View {
  @Binding var instructions: [AdditionalInstruction]
  @State private var editingID: String?

  var body: some View {
    Section {
      ForEach($instructions) { $instruction in
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            VStack(alignment: .leading, spacing: 3) {
              Text(instruction.title)
              if let note = note(for: instruction) {
                Text(note).font(.caption).foregroundStyle(.secondary)
              }
            }
            Spacer(minLength: 12)
            Button(editingID == instruction.id ? "Done" : "Edit") {
              editingID = editingID == instruction.id ? nil : instruction.id
            }
            .accessibilityLabel(
              "\(editingID == instruction.id ? "Finish editing" : "Edit") \(instruction.title)"
            )
            Toggle(instruction.title, isOn: $instruction.isEnabled)
              .labelsHidden()
              .toggleStyle(.switch)
              .controlSize(.mini)
          }

          if editingID == instruction.id {
            if instruction.defaultPrompt == nil {
              TextField("Name", text: $instruction.name, prompt: Text("Custom instruction"))
                .textFieldStyle(.roundedBorder)
            }
            TextEditor(text: $instruction.prompt)
              .font(.system(size: 12.5))
              .frame(height: 148)
              .scrollContentBackground(.hidden)
              .padding(6)
              .background(
                Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6)
              )
              .overlay {
                RoundedRectangle(cornerRadius: 6)
                  .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
              }
              .accessibilityLabel("\(instruction.title) instructions")
            HStack {
              Text("Saved as you type.")
                .font(.caption)
                .foregroundStyle(.secondary)
              Spacer()
              if let original = instruction.defaultPrompt {
                Button("Restore Default") { instruction.prompt = original }
                  .disabled(!instruction.isModified)
              } else {
                Button("Remove", role: .destructive) {
                  let id = instruction.id
                  instructions.removeAll { $0.id == id }
                  editingID = nil
                }
              }
            }
          }
        }
        .padding(.vertical, 2)
      }

      Button {
        let instruction = AdditionalInstruction(name: "Custom instruction", prompt: "")
        instructions.append(instruction)
        editingID = instruction.id
      } label: {
        Label("Add Instruction", systemImage: "plus")
      }
      .buttonStyle(.borderless)
    } header: {
      Text("Additional instructions")
    } footer: {
      Text("Added after the prompt, top to bottom. Dictate and Translate keep separate lists.")
        .settingsFooter()
    }
  }

  private func note(for instruction: AdditionalInstruction) -> String? {
    if instruction.defaultPrompt == nil { return "Custom" }
    return instruction.isModified ? "Modified" : nil
  }
}
