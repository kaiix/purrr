import SwiftUI

/// A status line whose symbol carries the semantic color. The words stay in primary ink, because
/// orange and green text is too faint to read on light surfaces.
struct StatusLabel: View {
  let text: String
  let symbol: String
  let tint: Color

  init(_ text: String, symbol: String, tint: Color) {
    self.text = text
    self.symbol = symbol
    self.tint = tint
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      Image(systemName: symbol)
        .foregroundStyle(tint)
        .accessibilityHidden(true)
      Text(text)
        .foregroundStyle(Color.primary)
    }
    .accessibilityElement(children: .combine)
  }
}
