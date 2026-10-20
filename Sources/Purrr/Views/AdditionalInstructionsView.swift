import SwiftUI

struct AdditionalInstructionsView: View {
  @Binding var instructions: [AdditionalInstruction]
  let mode: SessionMode
  let llmAvailable: Bool
  @State private var editingID: String?

  var body: some View {
    Section {
      ForEach($instructions) { $instruction in
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Toggle(isOn: $instruction.isEnabled) {
              VStack(alignment: .leading, spacing: 3) {
                Text(instruction.name.isEmpty ? "Custom instruction" : instruction.name)
                if instruction.isModified {
                  Text("Modified").font(.caption).foregroundStyle(.secondary)
                }
              }
            }
            .accessibilityLabel(instruction.name.isEmpty ? "Custom instruction" : instruction.name)
            Spacer(minLength: 12)
            Button(editingID == instruction.id ? "Done" : "Edit…") {
              editingID = editingID == instruction.id ? nil : instruction.id
            }
            .accessibilityLabel(
              "\(editingID == instruction.id ? "Finish editing" : "Edit") \(instruction.name)")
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
              .accessibilityLabel("\(instruction.name) instructions")
            HStack {
              Text("Changes are saved automatically. Empty instructions are ignored.")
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

      Button("Add Custom Instruction…") {
        let instruction = AdditionalInstruction(name: "Custom instruction", prompt: "")
        instructions.append(instruction)
        editingID = instruction.id
      }
    } header: {
      Text("Additional \(mode.title) instructions")
    } footer: {
      Text(
        llmAvailable
          ? "Enabled instructions apply to \(mode.title) only, in the order shown, after its base prompt. Conflicting instructions may give inconsistent results."
          : "Saved but inactive until the LLM is enabled and configured. \(mode.title) instructions are saved separately."
      )
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
