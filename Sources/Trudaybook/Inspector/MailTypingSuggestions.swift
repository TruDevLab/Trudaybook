import SwiftUI
import TrudaybookCore

/// Снимок цепочки принадлежит одному открытому ответу. Следующее нажатие
/// отменяет генерацию, но не начинает заново чтение кэша этого же письма.
@MainActor
private final class TypingHistory: ObservableObject {
    private var reading: Task<[String], Never>?

    deinit { reading?.cancel() }

    func reset() {
        reading?.cancel()
        reading = nil
    }

    func messages(model: AppModel, letter: TimelineItem?, quote: String?) async -> [String] {
        guard let letter else { return [] }
        if let reading { return await reading.value }
        let task = Task { await model.completionHistory(for: letter, quote: quote) }
        reading = task
        return await task.value
    }
}

/// Только редакторы исходящих писем. Заметки, тема и редактор подписи
/// используют те же поля AppKit, но не получают доступ к переписке.
struct MailTypingSuggestions: ViewModifier {
    let editor: RichTextController
    @StateObject private var history = TypingHistory()
    @EnvironmentObject private var model: AppModel
    @ObservedObject var ai: LocalAI
    let letter: TimelineItem?
    let quote: String?
    let subject: String
    let signature: String?
    let account: String?
    let paused: Bool

    private struct Context: Equatable {
        let provider: ObjectIdentifier
        let backend: AIBackend
        let modelID: String
        let letterID: String?
        let subject: String
        let signature: String?
        let account: String?
        let quote: String?
    }

    private var context: Context? {
        guard !paused, ai.enabled, ai.typingSuggestions, ai.importProgress == nil,
              ai.backend == .builtin ? ai.builtinAvailable : ai.isRunning,
              let id = ai.backend == .builtin ? ai.builtinModel?.id : ai.activeModel else { return nil }
        return Context(provider: ObjectIdentifier(model.quickMailProvider), backend: ai.backend, modelID: id,
                       letterID: letter?.id, subject: subject, signature: signature, account: account, quote: quote)
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: context, initial: true) { _, value in connect(value) }
            .onDisappear { connect(nil) }
    }

    private func connect(_ value: Context?) {
        history.reset()
        guard let value else { editor.completionProvider = nil; return }
        let anchor = letter
        editor.completionProvider = { [weak editor, weak model, history] prefix in
            guard let model, let text = editor?.textView?.string, !Task.isCancelled,
                  let range = MailModel.writingRange(in: text, signature: value.signature),
                  prefix.utf16.count <= NSMaxRange(range) else { return nil }
            let thread = await history.messages(model: model, letter: anchor, quote: value.quote)
            guard !Task.isCancelled, ObjectIdentifier(model.quickMailProvider) == value.provider,
                  let prompt = MailCompletion.prompt(prefix: prefix, subject: value.subject, thread: thread),
                  let raw = await model.ai.suggestContinuation(prompt), !Task.isCancelled else { return nil }
            return MailCompletion.suffix(from: raw, after: prefix)
        }
    }
}
