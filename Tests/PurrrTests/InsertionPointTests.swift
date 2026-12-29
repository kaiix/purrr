import AppKit
import Foundation
import XCTest

@testable import Purrr

final class InsertionPointTests: XCTestCase {
  func testKeepsOnlyTheCurrentParagraphAndHidesSecrets() throws {
    let point = try XCTUnwrap(
      InsertionPoint(before: "Private first line\nI bought ", after: " today.\nPrivate last line"))
    XCTAssertEqual(point.before, "I bought ")
    XCTAssertEqual(point.after, " today.")

    // An empty paragraph has nothing to fit into, so the request stays as it was.
    XCTAssertNil(InsertionPoint(before: "", after: ""))
    XCTAssertNil(InsertionPoint(before: "Earlier paragraph.\n", after: "\nLater paragraph."))
    XCTAssertNil(InsertionPoint(before: "  ", after: ""))

    let words = String(repeating: "word ", count: 200)
    let long = try XCTUnwrap(InsertionPoint(before: words + "last", after: "first " + words))
    XCTAssertTrue(long.before.hasSuffix(" last") && long.after.hasPrefix("first "))
    XCTAssertEqual(long.before.count + long.after.count, 300)

    // The key name is too far away to be sent, but its value must still be recognized.
    let secret = String(repeating: "x7Qp", count: 60)
    let masked = try XCTUnwrap(InsertionPoint(before: "api_key=\(secret) and then", after: ""))
    XCTAssertFalse(masked.before.contains("x7Qp"), masked.before)
    XCTAssertTrue(masked.before.hasSuffix("[hidden] and then"), masked.before)
    // A key needs no label. Ordinary numbers and names around the cursor stay readable.
    let unlabeled =
      "Use sk-" + String(repeating: "4fTz", count: 8) + " on 2026-12-29 for $5,000 in "
    XCTAssertEqual(
      InsertionPoint(before: unlabeled, after: "AppModel.swift.")?.before,
      "Use [hidden] on 2026-12-29 for $5,000 in ")
  }

  func testTakesTheInsertedTextWithItsSpacesOutOfThePassage() throws {
    func insert(_ before: String, _ after: String, _ text: String, _ passage: String?) throws
      -> String
    {
      try XCTUnwrap(InsertionPoint(before: before, after: after))
        .insertedText(text: text, passage: passage)
    }
    XCTAssertEqual(
      try insert("", "apples, pears", "For example:", "For example: apples, pears"),
      "For example: ")
    XCTAssertEqual(try insert("One.", "Three.", "Two.", "One. Two. Three."), " Two. ")
    XCTAssertEqual(try insert("我们买", "和梨。", "苹果", "我们买苹果和梨。"), "苹果")
    // Spaces that already exist are not doubled.
    XCTAssertEqual(try insert("I bought ", " today.", "fish", "I bought fish today."), "fish")
    XCTAssertEqual(try insert("Done.", "", "Next one.", "Done. Next one. "), " Next one.")
    // Never insert a second copy of the existing text when the model rewrote or dropped it.
    XCTAssertEqual(try insert("One.", "Three.", "Two.", "First. Two. Three."), "Two.")
    XCTAssertEqual(try insert("One.", "Three.", "Two.", "One.Three."), "Two.")
    XCTAssertEqual(try insert("One.", "Three.", "Two.", nil), "Two.")
  }

  func testRequestCarriesTheExistingTextAndFitsGuessesToo() throws {
    var configuration = LLMConfiguration(
      baseURL: "", apiKey: "", model: "", dictatePrompt: "Polish.", translatePrompt: "")
    configuration.insertionPoint = InsertionPoint(before: "Open", after: "now.")
    configuration.contextTerms = [ContextTerm(heard: "super base", guess: "Supabase")]
    let prompt = try TextProcessingPrompt.make(
      mode: .dictate, transcript: "Super base.", configuration: configuration)
    // The model reads the parts in the order they appear on screen.
    let positions = try [#""text_before":"Open""#, #""source_text""#, #""text_after":"now.""#]
      .map { try XCTUnwrap(prompt.userPayload.range(of: $0)).lowerBound }
    XCTAssertEqual(positions, positions.sorted())
    XCTAssertTrue(prompt.systemInstructions.contains(TextProcessingPrompt.insertionRules))
    XCTAssertEqual(
      prompt.finishedText(
        from:
          #"{"decisions":[{"id":0,"correct":true}],"text":"[[0]]","passage":"Open [[0]] now."}"#),
      " Supabase ")

    // Raw dictation makes no request, so nothing on screen may start one.
    var blank = LLMConfiguration(
      baseURL: "", apiKey: "", model: "", dictatePrompt: "", translatePrompt: "")
    blank.insertionPoint = configuration.insertionPoint
    let raw = try TextProcessingPrompt.make(
      mode: .dictate, transcript: "Hello.", configuration: blank)
    XCTAssertTrue(raw.isPassthrough)
  }
}
