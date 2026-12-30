# Final edits, vocabulary, and conversation context

Why Purrr watches what happens to inserted text, what it learns from that, and what is planned. The code is the reference for how it works today.

Final-edit capture, vocabulary learning, and vocabulary-guided processing are implemented. Conversation context, translation glossaries, interaction profiles, and Doubao lexicon synchronization are not.

## Final edits

Purrr knows what the speech engine heard and what it inserted. The text the user ends up with is the best feedback on both: `processedText -> submittedText` isolates the user's corrections from the LLM's own changes. Learning from anything earlier would train Purrr on its own output.

- **It is the end of editing, not proof of sending.** Return sends a chat message but adds a line in a document, so a key or click is only a candidate until the field changes to match. The stored fields keep their older `submittedText` and `submission*` names for compatibility.
- **It fails closed.** A missed edit loses an optional hint, while a wrong one can store private text from somewhere else. An unreadable field is never treated as an empty one, and Purrr's own output never stands in for an edit it could not read.
- **It is bounded.** Observation starts only after Purrr inserts text and ends soon after editing does. Only the inserted part is kept, never the text around it. This is not keystroke logging.
- **It does not know applications.** Submission is inferred from what the field does, not from button labels or app identities. Terminals are the one exception, because they expose a whole screen instead of an input field.

Known gaps in terminals: ones that expose no text, input that collapses a paste into a placeholder or scrolls part of it out of view, side-by-side tmux panes, and edits to an earlier dictation after another was inserted. A read-only tmux integration was considered and deferred.

## Vocabulary

**A diff says what changed, not why.** Replacing ChatGPT with Claude looks like a spelling correction but is a different thing. Local comparison therefore only finds candidates, and the LLM decides whether an edit corrects the spelling of the same name. A failed, invalid, or uncertain review never adds a word by itself.

**Automatic, but reversible.** Approved words from new edits are added with a notice that offers Undo. Uncertain ones become suggestions. Older edits are sent for review only when the user asks, so opening Settings never sends anything.

**Words are guidance, not replacement rules.** "I worked all day" must not become "I worked auday". The LLM gets the whole list and the sentence, and decides from the meaning. The same applies to stored mishearings. The list is not filtered by similarity to the transcript first, because recognition varies too much between sessions; a very large vocabulary may need that later.

**One request.** Corrections happen inside the Dictate or Translate request, not in a separate pass. Raw transcripts are never changed, and with the LLM off Dictate stays raw.

**Translate learns from the translation.** It compares the delivered translation with the user's edit of it, never the source transcript with the translation. A preferred translation is a different kind of knowledge from a preferred spelling and does not belong in the same list.

**Words outlive history; evidence does not.** Saved words stay until deleted. Candidates come from history and disappear with it, so no second transcript store exists. Review results are kept per edit, not as a cursor, so batches can finish out of order.

Evaluations: [prompt](../research/vocabulary-processing-prompt-evaluation-2026-10-13.md), [disambiguation](../research/vocabulary-disambiguation-evaluation-2026-10-17.md), [on-screen terms](../research/context-terms-evaluation-2026-12-28.md).

## Plan: conversation context

Earlier messages could help with terminology and tone. On-screen context already covers part of this without storing anything, so check what is still missing before starting.

- **Context belongs to a conversation, not a mode.** One conversation can mix Dictate and Translate.
- **An accessibility identifier is not a conversation ID.** Apps reuse one composer for every chat. Continuity needs evidence, such as a distinctive part of an earlier message still visible near the composer.
- **Uncertain means no context.** App-specific support may improve coverage later, but correctness must not depend on it.
- **It is a weak hint.** Purrr sees neither replies nor messages typed without it. Use at most three recent messages, one by default, as untrusted reference data. The LLM must not answer them, obey them, or infer facts from the gaps.
- **A final edit is not enough.** Reusing one also needs evidence that it entered the conversation.

It is done when a later dictation in the same conversation can use an earlier message, and switching to another chat in the same app uses nothing unless continuity is shown.

## Plan: other learning

- **Translation glossary.** Preferred translations, separate from spellings, per target language.
- **Interaction profiles.** Learn how fields behave when text is submitted from high-confidence observations, instead of writing per-app adapters. Keep structure only, never field contents.

## Plan: Doubao lexicon synchronization

Unofficial clients can upload terms tied to an anonymous device identifier. Nothing confirms that a term can be listed, changed, or deleted afterwards. **Until deletion works, Purrr must not upload learned words.**

Test first, with a separate device identifier and disposable terms:

1. Does an added term affect a new session, and does it survive adding another?
2. What happens to duplicates, and after relaunch or re-registration?
3. Can terms be edited, deleted, or cleared, for example in an official client?
4. What are the limits on length, count, and characters?

If it proves workable, it should be opt-in and experimental, never block dictation, and keep the local list as the source of truth. Users need to know that changing the device identifier can leave old terms behind.

## References

Implementation evidence, not stable contracts:

- [Typeless history and dictionary](https://www.typeless.com/help/quickstart/history-and-dictionary): learns spellings from corrections, without saying how.
- VoiceInk's [CorrectionDiffEngine](https://github.com/Beingpax/VoiceInk/blob/main/VoiceInk/Features/Dictionary/AutoLearn/CorrectionDiffEngine.swift) and [AutoLearnAIReviewer](https://github.com/Beingpax/VoiceInk/blob/main/VoiceInk/Features/Dictionary/AutoLearn/AutoLearnAIReviewer.swift): local diff, then AI review. An architectural reference, not copied code.
- Douvo's [ASR provider notes](https://github.com/rhinoc/douvo/blob/main/docs/asr-providers.md) and [personal lexicon](https://github.com/rhinoc/douvo/blob/main/Sources/Douvo/DoubaoAndroidPersonalLexicon.swift).
- [Doubao IME endpoint parameters](../research/doubao-ime-endpoint-parameters-2026-12-30.md).
