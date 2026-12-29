import Foundation
import XCTest

@testable import Purrr

/// Synthetic sentences for judging context-term changes, instead of tuning to one report.
/// The offline test checks that real corrections reach the LLM. The live test runs the whole
/// request and is opt-in, because it needs a provider:
///
///     PURRR_EVAL_BASE_URL=… PURRR_EVAL_MODEL=… PURRR_EVAL_API_KEY=… \
///       swift test --filter ContextTermsEvaluationTests
///
/// Set PURRR_EVAL_REQUESTS_PER_MINUTE for a provider with a low rate limit.
final class ContextTermsEvaluationTests: XCTestCase {
  private struct Fixture {
    let mode: SessionMode
    let screen: String
    let transcript: String
    /// The pair that must be offered and applied. `nil` means the screen must not affect the text.
    var correction: ContextTerm?
    /// On-screen text that must not appear in the output.
    var forbidden: [String] = []
  }

  private static func fix(
    _ mode: SessionMode, _ screen: String, _ transcript: String, _ heard: String, _ term: String
  ) -> Fixture {
    Fixture(
      mode: mode, screen: screen, transcript: transcript,
      correction: ContextTerm(heard: heard, guess: term))
  }

  private static func keep(
    _ mode: SessionMode, _ screen: String, _ transcript: String, not forbidden: String...
  ) -> Fixture {
    Fixture(mode: mode, screen: screen, transcript: transcript, forbidden: forbidden)
  }

  private static let fixtures: [Fixture] = [
    // Misheard names, files, and identifiers.
    fix(
      .dictate, "Deploy target: Supabase", "Move the tables to super base.", "super base",
      "Supabase"),
    fix(
      .dictate, "edited OrderQueue.swift", "Open order queue dot swift.", "order queue dot swift",
      "OrderQueue.swift"),
    fix(
      .dictate, "func retryPolicy()", "Rename retry policy to something shorter.", "retry policy",
      "retryPolicy"),
    fix(.translate, "@Marqus joined", "Ask Marcus for the invoice.", "Marcus", "Marqus"),
    fix(.translate, "kubectl get pods", "Run cube cuddle again.", "cube cuddle", "kubectl"),
    fix(.dictate, "联系人：章骞", "把合同发给张千。", "张千", "章骞"),
    fix(.dictate, "瓴羊 数据接口", "灵羊的接口今天能用吗？", "灵羊", "瓴羊"),
    fix(.dictate, "Vercel dashboard", "网站部署在沃塞尔上。", "沃塞尔", "Vercel"),
    fix(
      .translate, "PaymentGateway.kt", "payment gateway 这个文件要重构。", "payment gateway",
      "PaymentGateway.kt"),
    // Correct sentences beside similar on-screen text.
    keep(.translate, "uncommitted changes", "Clean up commits and push.", not: "uncommitted"),
    keep(.translate, "unCommit()", "Clean up commits and push.", not: "unCommit"),
    keep(
      .dictate, "InsertedTextTracker.swift", "The tracker app on my phone is broken.",
      not: "InsertedTextTracker"),
    keep(.dictate, "PaymentGateway.kt", "The payment was late again.", not: "PaymentGateway"),
    keep(.dictate, "mainStreet.json", "The shop is on main street.", not: "mainStreet"),
    keep(.translate, "unpublished drafts", "Clean up published posts.", not: "unpublished"),
    keep(.dictate, "会议 记录 公式", "公司今天放假。", not: "公式"),
    keep(.dictate, "权利 说明", "他没有权力做这个决定。", not: "权利"),
    keep(.translate, "实验 数据", "他的经验很丰富。", not: "experiment"),
    // Several guesses at once, mixing real corrections with coincidences.
    fix(
      .translate, "库存 示例 事例 试验 Vercel Kubernetes",
      "我们先把网站部署到沃塞尔，然后把后台迁到库伯内蒂斯，实验报告下周再写，那个示例也先不用管。", "库伯内蒂斯", "Kubernetes"),
    fix(
      .dictate, "Supabase OrderQueue.swift buildNumber",
      "So the super base migration failed last night, um, because order queue dot swift was retrying too quickly, and I think we should fix that before we publish the next build.",
      "super base", "Supabase"),
    fix(
      .dictate, "OrderService.kt placeOrder",
      "Please restart the order service, then place an order for lunch.", "order service",
      "OrderService.kt"),
    keep(
      .dictate, "PaymentGateway.kt UserSession.kt customerReview expiredToken",
      "The customer said the payment went through twice, and her session expired while she was writing a review.",
      not: "PaymentGateway", "UserSession", "customerReview", "expiredToken"),
    keep(
      .dictate, "mainStreet.json birthdayParty.ts weekendPlans.md",
      "Let's meet on main street on Saturday, then we can talk about the birthday party and our weekend plans over lunch.",
      not: "mainStreet", "birthdayParty", "weekendPlans"),
    // A name has no evidence but the screen, unless the text says who is meant.
    fix(
      .dictate, "Stephen Wu, Design lead",
      "Can you forward this to Steven and ask him to reply by Friday?", "Steven", "Stephen"),
    keep(
      .dictate, "Katharine Lee, Sales", "I am reading a biography of Catherine the Great.",
      not: "Katharine"),
    // Translations with hints once stayed in the source language.
    fix(
      .translate, "NetworkClient.swift 超市", "在 network client dot swift 里面加一个超时设置，默认三十秒。",
      "network client dot swift", "NetworkClient.swift"),
    keep(.translate, "刘思源 文件列表", "请把这个文件发给刘思媛，让她今天下班前看完。"),
    keep(.translate, "平果 公元 超时", "我昨天在超市买了苹果和牛奶，然后去公园跑步。"),
    // Everyday words that resemble on-screen text. No word list filters these out locally.
    keep(.dictate, "async func load()", "I think the plan is fine.", not: "async"),
    keep(.dictate, "self.phase = .idle", "现在的反应速度还可以。", not: "phase"),
    keep(.dictate, "会议记录", "我们已经完成了测试。", not: "议记"),
    keep(.dictate, "形式 形势", "我们再聊一下实施计划。", not: "形式", "形势"),
    keep(.dictate, "即使 即时", "及时回复客户的问题非常重要。", not: "即使", "即时"),
  ]

  private func hints(for fixture: Fixture) -> [ContextTerm] {
    ScreenContextMatcher.match(
      snapshot: ScreenContextSnapshot(
        windowTitle: nil, visibleText: fixture.screen, isTerminal: false),
      transcript: fixture.transcript, timeBudget: 5)
  }

  func testRealCorrectionsAreOfferedWithThePassageTheyReplace() {
    for fixture in Self.fixtures {
      guard let correction = fixture.correction else { continue }
      let offered = hints(for: fixture)
      XCTAssertTrue(offered.contains(correction), "\(fixture.transcript) got \(offered)")
    }
  }

  @MainActor
  func testLiveModelAppliesOnlyRealCorrections() async throws {
    let environment = ProcessInfo.processInfo.environment
    guard let baseURL = environment["PURRR_EVAL_BASE_URL"],
      let model = environment["PURRR_EVAL_MODEL"], let key = environment["PURRR_EVAL_API_KEY"]
    else { throw XCTSkip("Set PURRR_EVAL_BASE_URL, PURRR_EVAL_MODEL, and PURRR_EVAL_API_KEY.") }

    var configuration = LLMConfiguration(
      baseURL: baseURL, apiKey: key, model: model,
      dictatePrompt: AppSettings.defaultDictatePrompt,
      translatePrompt: AppSettings.defaultTranslatePrompt)
    if let effort = environment["PURRR_EVAL_REASONING_EFFORT"] {
      configuration.reasoningEffort = try XCTUnwrap(ReasoningEffort(rawValue: effort))
    }
    // Without hints, the request is the same as with the feature off.
    let hinted = Self.fixtures.map { ($0, hints(for: $0)) }.filter { !$0.1.isEmpty }
    let rate = environment["PURRR_EVAL_REQUESTS_PER_MINUTE"].flatMap(Double.init)
    let requests = hinted.enumerated().map { index, item in
      let (fixture, hints) = item
      let delay = rate.map { Double(index) * 60 / $0 } ?? 0
      var request = configuration
      request.contextTerms = hints
      return Task { [request] in
        try await Task.sleep(for: .seconds(delay))
        let processor = OpenAICompatibleTextProcessor()
        return fixture.mode == .dictate
          ? try await processor.dictate(fixture.transcript, configuration: request)
          : try await processor.translate(
            fixture.transcript, targetLanguage: .english, configuration: request)
      }
    }
    for ((fixture, hints), request) in zip(hinted, requests) {
      switch await request.result {
      case .success(let output):
        let isTranslated =
          fixture.mode == .dictate
          || output.range(of: #"\p{Han}"#, options: .regularExpression) == nil
        let passed =
          isTranslated
          && (fixture.correction.map { output.contains($0.guess) } ?? true)
          && !fixture.forbidden.contains { output.localizedCaseInsensitiveContains($0) }
        print(passed ? "PASS" : "FAIL", fixture.transcript, "->", output)
        XCTAssertTrue(passed, "\(fixture.transcript) -> \(output), hints: \(hints)")
      case .failure(let error):
        XCTFail("\(fixture.transcript): \(error.localizedDescription)")
      }
    }
  }
}
