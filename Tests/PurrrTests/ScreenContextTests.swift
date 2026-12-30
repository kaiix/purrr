import AppKit
import Foundation
import XCTest
import os

@testable import Purrr

final class ScreenContextTests: XCTestCase {
  private let denseSlackAndTerminalSnapshot = ScreenContextSnapshot(
    windowTitle: "#purrr-dev — Slack · ⚪14h",
    visibleText: """
      alice: 刚才和瓴羊的张骞聊了硗瘠土壤的数据接口，重庆那边的银行测试已经过了。
      bob: 我改了 Sources/Purrr/InsertedTextTracker.swift 和 AppModel.swift，以及 kAXSelectedTextAttribute。
      carol: 线上跑在 Supabase、Vercel 和 Kubernetes (K8s) 上，终端用 WezTerm 和 typeless。
      dave: 联系人强宁。测试密钥 DB_PASSWORD=sunflower, api_key="my-secret-value", sk-proj-9a8f7c6b5d4e3f2a1b0c9d8e7f6a5b4c, ghp_1234567890abcdef1234567890abcdef1234。
      eve: commit 8fd12d5f79c8758ca969e5aa61068a011092f395, date 2026-12-28, ip 192.168.1.50, swift build --package-path /tmp/repo, https://internal.example.com/api?secret=xyz, io.github, example.com, 手机 13800138000, alice@example.com, 地址 北京市朝阳区建国路88号。
      """,
    isTerminal: false
  )

  func testOrdinarySpeechAndAlreadyCorrectTermsEmitNothing() {
    XCTAssertEqual(
      matchedTerms(
        snapshot: denseSlackAndTerminalSnapshot,
        transcript: "好的，没问题，我待会看看。"
      ),
      []
    )
    XCTAssertEqual(
      matchedTerms(
        snapshot: denseSlackAndTerminalSnapshot,
        transcript: "我在 WezTerm 里改了 Supabase 配置。"
      ),
      []
    )
    let commonEnglishScreen = ScreenContextSnapshot(
      windowTitle: "Editor",
      visibleText: "key case logo code mode data view user page list form text",
      isTerminal: false
    )
    XCTAssertEqual(
      matchedTerms(
        snapshot: commonEnglishScreen,
        transcript: "开始检查报告和配置，看看结果。"
      ),
      []
    )
  }

  func testSimilarSoundingOrdinaryWordsAreNeverSuggested() {
    // Regression: "up commits" sounds like `uncommitted`, and the hint turned this sentence into
    // "Clean up uncommitted commits and push."
    let screen = ScreenContextSnapshot(
      windowTitle: "Uncommitted changes",
      visibleText: "uncommitted committed committing commands typeless",
      isTerminal: true
    )
    XCTAssertEqual(
      matchedTerms(snapshot: screen, transcript: "Clean up commits and push."), [])
    // Unknown words on the same screen still correct a misheard name.
    XCTAssertEqual(
      matchedTerms(snapshot: screen, transcript: "Open TypeList."), ["typeless"])
  }

  func testHintsPairEachTermWithTheWholePassageItResembles() {
    func hints(_ screen: String, _ transcript: String) -> [ContextTerm] {
      ScreenContextMatcher.match(
        snapshot: ScreenContextSnapshot(windowTitle: nil, visibleText: screen, isTerminal: false),
        transcript: transcript, now: { 0 })
    }
    // The bare stem matches too, but replacing only that would leave "dot swift" behind.
    XCTAssertEqual(
      hints("AppModel.swift", "Open App model dot Swift, then stop."),
      [ContextTerm(heard: "App model dot Swift", guess: "AppModel.swift")])
    XCTAssertEqual(hints("瓴羊", "我问了灵羊的人"), [ContextTerm(heard: "灵羊", guess: "瓴羊")])
    XCTAssertEqual(hints("Vercel", "部署到沃塞尔"), [ContextTerm(heard: "沃塞尔", guess: "Vercel")])
    // Words in separate sentences are not one spoken term.
    XCTAssertEqual(hints("webHook", "Search the web. Hook it up later."), [])
    XCTAssertEqual(
      hints("webHook", "Call the web hook."), [ContextTerm(heard: "web hook", guess: "webHook")])
  }

  func testMultiWordMatchMustNotAbsorbAnUnrelatedNeighbor() {
    let screen = ScreenContextSnapshot(
      windowTitle: nil, visibleText: "unCommit() uses Supabase", isTerminal: false)
    XCTAssertEqual(
      matchedTerms(snapshot: screen, transcript: "Clean up commits and push."), [])
    // Every word of a split name contributes, so it still matches.
    XCTAssertEqual(
      matchedTerms(snapshot: screen, transcript: "Deploy super base today."),
      ["Supabase"])
  }

  func testOrdinaryWordsCoverInflectionsButNotNamesOrIdentifiers() {
    let words = [
      "uncommitted", "Settings", "running", "entries", "aardvark", "zymotic",
    ]
    for word in words {
      XCTAssertTrue(OrdinaryEnglishWords.contains(word), word)
    }
    for name in ["typeless", "auday", "Supabase", "Marcus", "startClock", "K8s", "README"] {
      XCTAssertFalse(OrdinaryEnglishWords.contains(name), name)
    }
  }

  func testChineseRareHomophonesNearHomophonesAndPolyphonesMatchCleanly() {
    let rareHits = matchedTerms(
      snapshot: denseSlackAndTerminalSnapshot,
      transcript: "我刚看了一下灵羊的张千，聊了敲击土壤的数据。"
    )
    XCTAssertTrue(rareHits.contains("瓴羊"), "Expected 瓴羊 in \(rareHits)")
    XCTAssertTrue(rareHits.contains("张骞"), "Expected 张骞 in \(rareHits)")
    XCTAssertTrue(rareHits.contains("硗瘠"), "Expected 硗瘠 in \(rareHits)")
    // Flanking unchanged characters and boundary-straddle fragments must not leak through.
    XCTAssertFalse(rareHits.contains("瓴羊的张"))
    XCTAssertFalse(rareHits.contains("聊了硗瘠"))
    XCTAssertFalse(rareHits.contains("瘠土"))

    // Distinct-initial 2-char pairs (e.g. `记一` vs `试已`) must not trigger near-homophone hits.
    XCTAssertEqual(
      matchedTerms(
        snapshot: denseSlackAndTerminalSnapshot,
        transcript: "帮我打开 Notion 记一下。",
        excluding: ["notion"]
      ),
      []
    )

    let nearNameHits = matchedTerms(
      snapshot: denseSlackAndTerminalSnapshot,
      transcript: "等会我问一下清宁这个接口。"
    )
    XCTAssertTrue(nearNameHits.contains("强宁"), "Expected 强宁 in \(nearNameHits)")

    let polyphoneHits = matchedTerms(
      snapshot: denseSlackAndTerminalSnapshot,
      transcript: "虫庆那边的测试过了吗？"
    )
    XCTAssertTrue(polyphoneHits.contains("重庆"), "Expected 重庆 in \(polyphoneHits)")
  }

  func testCodeIdentifiersSpokenExtensionsSoftWrapsAndCrossScriptMatch() {
    let terminalSnapshot = ScreenContextSnapshot(
      windowTitle: "purrr — zsh",
      visibleText: """
        12345678901234567890123456789012345678901234567890123456789012345678 SessionCont
        extProvider updated in Sources/Purrr/AppModel.swift & InsertedTextTracker.swift
        Using Supabase, Vercel, vercel, Kubernetes (K8s), WezTerm, typeless.
        Checked kAXSelectedTextAttribute and focusedElement in startClock/stopClock.
        Reviewing userPermissions alongside github and a Settings button.
        Shorter prose line mentioning Supabase
        provider on the next line.
        """,
      isTerminal: true
    )

    let codeHits = matchedTerms(
      snapshot: terminalSnapshot,
      transcript:
        "我看了一下 session context provider、app model dot swift、inserted text tracker、Focus Elements、starting clock、TypeList，准备在 west term 里跑 k 8 s。"
    )
    XCTAssertTrue(codeHits.contains("SessionContextProvider"), "Got \(codeHits)")
    XCTAssertTrue(codeHits.contains("AppModel.swift"), "Got \(codeHits)")
    XCTAssertTrue(codeHits.contains("InsertedTextTracker.swift"), "Got \(codeHits)")
    XCTAssertTrue(codeHits.contains("focusedElement"), "Got \(codeHits)")
    XCTAssertTrue(codeHits.contains("startClock"), "Got \(codeHits)")
    XCTAssertTrue(codeHits.contains("typeless"), "Got \(codeHits)")
    XCTAssertTrue(codeHits.contains("WezTerm"), "Got \(codeHits)")
    XCTAssertTrue(codeHits.contains("K8s"), "Got \(codeHits)")
    XCTAssertFalse(
      codeHits.contains("test"), "Short ordinary lowercase word should not fuzzy-match")
    XCTAssertFalse(
      matchedTerms(snapshot: terminalSnapshot, transcript: "check user submissions")
        .contains("userPermissions"),
      "Unrelated compound phrase must not fuzzy-match userPermissions"
    )

    // Deep paths longer than 64 chars must keep the trailing filename intact without splitting.
    let longPathSnapshot = ScreenContextSnapshot(
      windowTitle: "Xcode",
      visibleText:
        "Edited /Users/kaiix/Library/Developer/Xcode/DerivedData/Purrr/Sources/InsertedTextTracker.swift",
      isTerminal: false
    )
    let longPathHits = matchedTerms(
      snapshot: longPathSnapshot, transcript: "check tracker in inserted text tracker")
    XCTAssertTrue(longPathHits.contains("InsertedTextTracker.swift"), "Got \(longPathHits)")
    XCTAssertFalse(longPathHits.contains("ertedTextTracker.swift"), "Got \(longPathHits)")

    // Spoken "dot" must match full compact tokens (e.g. `AppModel.swift`), not bare stems.
    let dotStemSnapshot = ScreenContextSnapshot(
      windowTitle: "Editor",
      visibleText: "Opened UserName.swift in project",
      isTerminal: false
    )
    XCTAssertFalse(
      matchedTerms(snapshot: dotStemSnapshot, transcript: "set user dot name to null")
        .contains("UserName.swift")
    )
    XCTAssertFalse(
      ScreenContextMatcher.unwrapSoftWrappedLines(terminalSnapshot.visibleText)
        .contains("Supabaseprovider"),
      "Prose line well short of terminal width must not unwrap into next line"
    )

    // Pure case-only ordinary words ("Settings" button, lowercase "github" vs "GitHub") are skipped.
    let caseOnlyHits = matchedTerms(
      snapshot: terminalSnapshot,
      transcript: "Open GitHub settings now."
    )
    XCTAssertFalse(caseOnlyHits.contains("github"), "Got \(caseOnlyHits)")
    XCTAssertFalse(caseOnlyHits.contains("Settings"), "Got \(caseOnlyHits)")

    // A filename needs no spoken extension.
    let stemHits = matchedTerms(
      snapshot: terminalSnapshot,
      transcript: "你帮我看下 app model 那个文件。"
    )
    XCTAssertTrue(stemHits.contains("AppModel.swift"), "Got \(stemHits)")

    // Part of a name must not suggest the longer name: "The tracker app on my phone" once became
    // "The InsertedTextTracker.swift app on my phone".
    XCTAssertEqual(
      matchedTerms(
        snapshot: ScreenContextSnapshot(
          windowTitle: nil,
          visibleText: "InsertedTextTracker.swift PaymentGateway.kt kAXSelectedTextAttribute",
          isTerminal: false),
        transcript: "The tracker app says the payment is late. Copy the k ax selected text."),
      [])

    // Multi-syllable cross-script transliterations + global vocabulary exclusion + case-variant dedup.
    let crossScriptHits = matchedTerms(
      snapshot: terminalSnapshot,
      transcript: "我们把数据迁到苏帕贝斯，用沃塞尔和库伯内蒂斯部署。",
      excluding: ["Supabase"]
    )
    XCTAssertFalse(crossScriptHits.contains("Supabase"), "Global vocabulary must be excluded")
    XCTAssertEqual(
      crossScriptHits.filter { $0.lowercased() == "vercel" }, ["Vercel"],
      "Case variants must dedupe deterministically to richer casing: \(crossScriptHits)"
    )
    XCTAssertTrue(crossScriptHits.contains("Kubernetes"), "Got \(crossScriptHits)")
  }

  func testTransliterationCoversTheWholeSpokenName() {
    // Replacing only part of the name would leave a spoken syllable behind.
    let hits = ScreenContextMatcher.match(
      snapshot: .init(
        windowTitle: nil, visibleText: "Vercel and Kubernetes status", isTerminal: false),
      transcript: "先部署到沃塞尔，然后把后台迁到库伯内蒂斯。", now: { 0 })
    XCTAssertEqual(
      Set(hits.map { "\($0.heard) -> \($0.guess)" }),
      ["沃塞尔 -> Vercel", "库伯内蒂斯 -> Kubernetes"])
  }

  func testSensitiveContentAndNoisyTokensAreScrubbedBeforeMatching() {
    let syntheticLongKey =
      "sk_" + "live_" + String(repeating: "9876543210abcdef", count: 4) + "tailpart"
    let secretRichSnapshot = ScreenContextSnapshot(
      windowTitle: "#ops — Slack",
      visibleText: """
        \(denseSlackAndTerminalSnapshot.visibleText)
        {"password": "marigold"}
        SECRET_KEY=daffodil
        password => 'bluebell'
        token := camellia
        secret == magnolia
        Authorization: Bearer tok_secret_lavender99
        cli --password tulip --token orchid
        authkey=wisteria
        密码：jasmine，密码是azalea，密码 => lotus
        password is poppy, password is: iris
        author: Marcus
        stripe \(syntheticLongKey)
        """,
      isTerminal: false
    )
    // Even if the speaker echoes words near secrets, flags, hashes, domains, or addresses,
    // none of those scrubbed items may appear as guesses.
    let hits = matchedTerms(
      snapshot: secretRichSnapshot,
      transcript:
        "sunflower marigold daffodil bluebell camellia magnolia lavender tulip orchid wisteria jasmine azalea lotus poppy iris tailpart secret value package path example com io github 朝阳区建国路 alice example 192 168"
    )
    for forbidden in [
      "sunflower", "marigold", "daffodil", "bluebell", "camellia", "magnolia",
      "tulip", "orchid", "wisteria", "jasmine", "azalea", "lotus", "poppy", "iris", "tailpart",
      "package-path", "example.com", "io.github",
    ] {
      XCTAssertFalse(hits.contains(forbidden), "Scrubbed token \(forbidden) leaked: \(hits)")
    }
    XCTAssertFalse(
      hits.contains(where: {
        $0.hasPrefix("sk-") || $0.hasPrefix("sk_") || $0.hasPrefix("ghp_")
          || $0.contains("lavender") || $0.contains("@")
      }),
      "Credential leaked: \(hits)"
    )
    XCTAssertFalse(
      hits.contains(where: { $0.contains("朝阳") || $0.contains("建国路") }),
      "Physical address leaked: \(hits)"
    )
    XCTAssertTrue(
      matchedTerms(snapshot: secretRichSnapshot, transcript: "ask Marqus about this")
        .contains("Marcus"),
      "Benign author field must not be scrubbed as auth secret"
    )

    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("sk-proj-abc1234567890"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("sk_live_9876543210abcdef"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("ghp_1234567890abcdef"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("aBcDeFgHiJkLmNoPqR123"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("--package-path"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("8fd12d5f79c8758ca9"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("2026-12-28"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("192.168.1.50"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("example.com"))
    XCTAssertTrue(ScreenContextMatcher.isSensitiveOrNoisyToken("io.github"))
    XCTAssertFalse(ScreenContextMatcher.isSensitiveOrNoisyToken("AppModel.swift"))
    XCTAssertFalse(ScreenContextMatcher.isSensitiveOrNoisyToken("InsertedTextTracker.swift"))
    XCTAssertFalse(ScreenContextMatcher.isSensitiveOrNoisyToken("SessionContextProvider"))
  }

  func testWorstCaseDenseScreenAndLongDictationStayBoundedInTime() {
    let denseChinese = String(repeating: "这是一个普通的测试段落用于验证性能边界不会卡顿。", count: 200)
    let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    let denseLatin = (0..<260).map { idx in
      "Identifier\(letters[idx / 26])\(letters[idx % 26])Module"
    }.joined(separator: " ")
    let longUnbroken = String(repeating: "a", count: 4_000)
    let snapshot = ScreenContextSnapshot(
      windowTitle: "Dense Window",
      visibleText: "\(denseChinese)\n\(denseLatin)\n\(longUnbroken)\nAppModel.swift",
      isTerminal: false
    )
    let longTranscript =
      String(repeating: "我们今天讨论一下普通接口流程和性能表现。", count: 25)
      + " reviewing ordinary service handler module performance and app model dot swift"
    // Processor time leaves out waiting for a busy machine, but still grows with the work done.
    func processorTime() -> TimeInterval {
      TimeInterval(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9
    }
    let startedAt = processorTime()
    let hits = matchedTerms(snapshot: snapshot, transcript: longTranscript, now: processorTime)
    let elapsed = processorTime() - startedAt
    XCTAssertLessThan(elapsed, 0.25, "Worst-case match took \(elapsed)s")
    XCTAssertLessThanOrEqual(hits.count, ScreenContextMatcher.maximumTerms)
    XCTAssertTrue(
      hits.contains("AppModel.swift"),
      "Cheap exact Latin match must survive dense Chinese screens: \(hits)"
    )

    // Deterministically expire the budget immediately after scrubbing: exact Latin matches must
    // still succeed without running fuzzy or Chinese loops.
    var clockCalls = 0
    let expiredHits = matchedTerms(
      snapshot: ScreenContextSnapshot(
        windowTitle: "Editor", visibleText: "Updated AppModel.swift and 瓴羊", isTerminal: false),
      transcript: "check app model dot swift and 灵羊",
      timeBudget: 0.08,
      now: {
        clockCalls += 1
        return clockCalls <= 3 ? 0.0 : 1.0
      }
    )
    XCTAssertEqual(expiredHits, ["AppModel.swift"])
  }

  func testSecurityExclusionsAndContainerSkipRules() {
    XCTAssertTrue(
      ScreenContextCapture.isSensitiveApplication(bundleIdentifier: "com.1password.1password"))
    XCTAssertTrue(
      ScreenContextCapture.isSensitiveApplication(bundleIdentifier: "com.apple.Passwords"))
    XCTAssertTrue(
      ScreenContextCapture.isSensitiveApplication(bundleIdentifier: "com.bitwarden.desktop"))
    XCTAssertFalse(
      ScreenContextCapture.isSensitiveApplication(bundleIdentifier: "com.tinyspeck.slackmacgap"))

    XCTAssertTrue(ScreenContextCapture.isPrivateBrowsingTitle("GitHub — Private Browsing"))
    XCTAssertTrue(ScreenContextCapture.isPrivateBrowsingTitle("Google Chrome (Incognito)"))
    XCTAssertTrue(ScreenContextCapture.isPrivateBrowsingTitle("无痕浏览 — Chrome"))
    XCTAssertFalse(ScreenContextCapture.isPrivateBrowsingTitle("#purrr-dev — Slack"))

    // Top-level native window toolbar is skipped, while ARIA toolbars inside AXWebArea are kept.
    XCTAssertTrue(
      ScreenContextCapture.shouldSkipContainer(
        role: "AXToolbar", subrole: "", roleDescription: "toolbar", depth: 1, insideWebArea: false
      )
    )
    XCTAssertFalse(
      ScreenContextCapture.shouldSkipContainer(
        role: "AXToolbar", subrole: "", roleDescription: "toolbar", depth: 11, insideWebArea: true
      )
    )
    XCTAssertTrue(
      ScreenContextCapture.shouldSkipContainer(
        role: "AXGroup", subrole: "AXApplicationGroup", roleDescription: "sidebar", depth: 15,
        insideWebArea: true
      )
    )
    XCTAssertTrue(
      ScreenContextCapture.shouldSkipContainer(
        role: "AXOutline", subrole: "", roleDescription: "outline", depth: 18, insideWebArea: true
      )
    )
    // macOS password fields expose role AXTextField with subrole AXSecureTextField.
    XCTAssertTrue(
      ScreenContextCapture.shouldSkipContainer(
        role: "AXTextField", subrole: "AXSecureTextField", roleDescription: "secure text field",
        depth: 10, insideWebArea: true
      )
    )
    XCTAssertTrue(
      ScreenContextCapture.shouldSkipContainer(
        role: "AXGroup", subrole: "", roleDescription: "侧边栏", depth: 8, insideWebArea: true
      )
    )
  }

  @MainActor
  func testAppModelUsesOnScreenContextByDefaultRespectsToggleGraceAndNeverRunsOnRetry()
    async throws
  {
    let suiteName = "ScreenContextTests.\(UUID())"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName)
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    let pasteboard = NSPasteboard.withUniqueName()
    addTeardownBlock {
      pasteboard.releaseGlobally()
      defaults.removePersistentDomain(forName: suiteName)
      try? FileManager.default.removeItem(at: root)
    }

    let settings = AppSettings(defaults: defaults, apiKey: "test-key")
    settings.llmEnabled = true
    settings.baseURL = "https://example.invalid/v1"
    settings.model = "test-model"
    // Enabled by default, with an explicit toggle to disable.
    XCTAssertTrue(settings.onScreenContextEnabled)

    let input = StubRecordingInput()
    let speech = StubSpeechEngine()
    let processor = RecordingTextProcessor()
    let capture = StubScreenContextCapture(
      snapshot: ScreenContextSnapshot(
        windowTitle: "#purrr-dev — Slack",
        visibleText: "刚才和瓴羊聊了 AppModel.swift 的改动。",
        isTerminal: false
      )
    )
    let model = AppModel(
      settings: settings,
      history: HistoryStore(storageURL: root),
      vocabularyStore: VocabularyStore(storageURL: root),
      delivery: TextDeliveryService(
        frontmostApplication: { NSRunningApplication.current },
        pasteboard: pasteboard
      ),
      audioRecorder: input,
      speechEngine: speech,
      textProcessor: processor,
      screenContextCapture: capture,
      screenContextGraceTimeout: 0.05
    )

    func runDictation(_ transcript: String) async throws {
      model.toggle(.dictate)
      try XCTUnwrap(input.requests.last).succeed()
      model.toggle(.dictate)
      let sessionID = try XCTUnwrap(speech.lastSessionID)
      speech.onEvent?(sessionID, .final(transcript))
      let deadline = Date().addingTimeInterval(2)
      while model.phase != .succeeded && Date() < deadline {
        if case .failed = model.phase { break }
        try await Task.sleep(for: .milliseconds(10))
      }
    }

    // 1) Enabled by default: capture survives recording start/stop and matches relevant terms.
    capture.delay = 0.015
    try await runDictation("我看了一下灵羊和 app model")
    XCTAssertEqual(capture.callCount, 1)
    let matched = try XCTUnwrap(processor.receivedContextTerms.last)
    XCTAssertTrue(matched.contains("瓴羊"), "Expected 瓴羊 in \(matched)")
    XCTAssertTrue(matched.contains("AppModel.swift"), "Expected AppModel.swift in \(matched)")

    // 2) Turned off (and persisted across reload): capture is not invoked and contextTerms stay empty.
    settings.onScreenContextEnabled = false
    XCTAssertFalse(AppSettings(defaults: defaults, apiKey: "test-key").onScreenContextEnabled)
    try await runDictation("我看了一下灵羊和 app model")
    XCTAssertEqual(capture.callCount, 1)
    XCTAssertEqual(processor.receivedContextTerms.last, [])

    // Fitting into existing text has its own switch. The joining space is inserted, but is not
    // part of what the user said.
    XCTAssertEqual(processor.receivedInsertionPoints.last??.before, "Existing text.")
    processor.reply = " Next sentence."
    try await runDictation("next sentence")
    XCTAssertEqual(pasteboard.string(forType: .string), " Next sentence.")
    XCTAssertEqual(model.history.entries.first?.processedText, "Next sentence.")
    processor.reply = nil
    settings.fitsExistingText = false
    XCTAssertFalse(AppSettings(defaults: defaults, apiKey: "test-key").fitsExistingText)
    try await runDictation("next sentence")
    XCTAssertEqual(processor.receivedInsertionPoints.last, .some(nil))

    // Re-enable for remaining checks.
    settings.fitsExistingText = true
    settings.onScreenContextEnabled = true

    // 3) Slow capture exceeding grace timeout does not stall processing and omits contextTerms.
    capture.delay = 1.0
    let start = CFAbsoluteTimeGetCurrent()
    try await runDictation("我看了一下灵羊")
    let elapsed = CFAbsoluteTimeGetCurrent() - start
    XCTAssertLessThan(elapsed, 0.5, "Grace timeout should prevent stalling on slow AX capture")
    XCTAssertEqual(processor.receivedContextTerms.last, [])

    // 4) History retry must never capture the current screen.
    capture.delay = 0
    let countBeforeRetry = capture.callCount
    let failedEntry = HistoryEntry(
      id: UUID(),
      completedAt: Date(),
      mode: .dictate,
      audioFileName: nil,
      rawTranscript: "我看了一下灵羊",
      processedText: nil,
      targetLanguage: nil,
      status: .failed,
      failureStage: .languageModel,
      failureMessage: "Temporary error",
      usedRawFallback: false
    )
    let retryModel = AppModel(
      settings: settings,
      history: HistoryStore(storageURL: root),
      vocabularyStore: VocabularyStore(storageURL: root),
      delivery: TextDeliveryService(
        frontmostApplication: { NSRunningApplication.current },
        pasteboard: pasteboard
      ),
      audioRecorder: input,
      speechEngine: speech,
      textProcessor: processor,
      screenContextCapture: capture,
      screenContextGraceTimeout: 0.05
    )
    retryModel.retry(failedEntry)
    let retryDeadline = Date().addingTimeInterval(2)
    while retryModel.phase != .succeeded && Date() < retryDeadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(capture.callCount, countBeforeRetry)
    XCTAssertEqual(processor.receivedInsertionPoints.last, .some(nil))
    XCTAssertEqual(processor.receivedContextTerms.last, [])
  }
}

/// Matches with the clock stopped, so that a busy machine cannot use up the time budget. Tests of
/// the budget itself pass their own clock.
private func matchedTerms(
  snapshot: ScreenContextSnapshot, transcript: String, excluding vocabulary: [String] = [],
  timeBudget: TimeInterval = ScreenContextMatcher.defaultTimeBudgetSeconds,
  now: () -> CFAbsoluteTime = { 0 }
) -> [String] {
  ScreenContextMatcher.match(
    snapshot: snapshot, transcript: transcript, excluding: vocabulary, timeBudget: timeBudget,
    now: now
  ).map(\.guess)
}

private final class StubScreenContextCapture: ScreenContextCapturing, @unchecked Sendable {
  private let state = OSAllocatedUnfairLock(initialState: (calls: 0, delay: TimeInterval(0)))
  let snapshot: ScreenContextSnapshot?

  init(snapshot: ScreenContextSnapshot?) {
    self.snapshot = snapshot
  }

  var callCount: Int {
    state.withLock { $0.calls }
  }

  var delay: TimeInterval {
    get { state.withLock { $0.delay } }
    set { state.withLock { $0.delay = newValue } }
  }

  func insertionPoint(for destination: CapturedDestination) async -> InsertionPoint? {
    InsertionPoint(before: "Existing text.", after: "")
  }

  func capture(for destination: CapturedDestination) async -> ScreenContextCaptureOutcome {
    let delay = state.withLock { state -> TimeInterval in
      state.calls += 1
      return state.delay
    }
    guard !Task.isCancelled else { return .unavailable }
    if delay > 0 {
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled else { return .unavailable }
    }
    return snapshot.map(ScreenContextCaptureOutcome.captured) ?? .unavailable
  }
}

private final class RecordingTextProcessor: TextProcessor {
  var receivedContextTerms: [[String]] = []
  var receivedInsertionPoints: [InsertionPoint?] = []
  var reply: String?

  func dictate(_ transcript: String, configuration: LLMConfiguration) async throws -> String {
    receivedContextTerms.append(configuration.contextTerms.map(\.guess))
    receivedInsertionPoints.append(configuration.insertionPoint)
    return reply ?? transcript
  }

  func translate(
    _ transcript: String, targetLanguage: TranslationLanguage, configuration: LLMConfiguration
  ) async throws -> String {
    receivedContextTerms.append(configuration.contextTerms.map(\.guess))
    receivedInsertionPoints.append(configuration.insertionPoint)
    return reply ?? transcript
  }

  func validate(configuration: LLMConfiguration) async throws {}
  func listModels(baseURL: String, apiKey: String) async throws -> [String] { [] }
  func reviewVocabulary(
    _ candidates: [VocabularyCandidate], configuration: LLMConfiguration
  ) async throws -> [VocabularyReviewDecision] { [] }
}

private final class StubRecordingInput: RecordingInput {
  struct Request {
    let id: UInt64
    let completion: @MainActor (Result<PreparedMicrophone, Error>) -> Void

    @MainActor func succeed() {
      completion(
        .success(
          PreparedMicrophone(
            Microphone(id: "stub", name: "Stub Mic"),
            unopened: nil,
            tailDrain: 0
          )
        )
      )
    }
  }

  var hasPermission = true
  var onPCMChunk: ((Data) -> Void)?
  var onLevel: ((UInt64, Double) -> Void)?
  var onInterruption: ((UInt64) -> Void)?
  var requests: [Request] = []

  func requestPermission() async -> Bool { true }
  func startHoldingAudio(using microphone: Microphone?) {}
  func prepare(
    using microphone: Microphone?, fromHold: Bool, sessionID: UInt64,
    completion: @escaping @MainActor (Result<PreparedMicrophone, Error>) -> Void
  ) {
    requests.append(Request(id: sessionID, completion: completion))
  }
  func startStreaming(sessionID: UInt64) {}
  func cancelPreparation(keeping completion: (@MainActor (AudioRecording) -> Void)?) {}
  func stop() -> AudioRecording { AudioRecording(pcmData: Data([1, 2, 3, 4]), duration: 0.1) }
}

private final class StubSpeechEngine: SpeechEngine {
  var onEvent: ((UInt64, SpeechEngineEvent) -> Void)?
  var lastSessionID: UInt64?

  func start(sessionID: UInt64) throws { lastSessionID = sessionID }
  func send(_ pcm: Data) {}
  func finish() {}
  func cancel() {}
}
