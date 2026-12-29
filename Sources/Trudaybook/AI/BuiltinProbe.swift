import Foundation
import TrudaybookCore

extension LocalAI {
    func probeImport(_ url: URL) async {
        let previous = builtinModel
        importModel(from: url)
        while importProgress != nil { try? await Task.sleep(for: .milliseconds(100)) }
        let success = builtinError == nil && builtinModel != nil && backend == .builtin
        DebugLog.write("проба импорта: готово \(success), активная сохранена \(previous == builtinModel), моделей \(builtinModels.count)")
    }

    /// Только отдельный бандл --demo --snapshot. Держим копию в кэше
    /// демо для следующих проверок редактора, источник остаётся на месте.
    func probeBuiltin() async {
        guard backend == .builtin, builtinAvailable else {
            DebugLog.write("проба движка: служба недоступна")
            return
        }
        if !builtinInstalled, let url = builtinSource {
            importModel(from: url)
            while importProgress != nil { try? await Task.sleep(for: .milliseconds(100)) }
        }
        guard builtinInstalled else {
            DebugLog.write("проба движка: нет проверенного файла")
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        let review = (try? await checkBuiltinExample().get()) == true
        let checked = ProcessInfo.processInfo.systemUptime
        let letters = [
            MailModel.Letter(key: "m1", subject: "Budget", from: "Anna", snippet: "Please approve the budget by 17:00 today.", bulk: false),
            MailModel.Letter(key: "m2", subject: "Login", from: "Service", snippet: "Automated notification of a successful sign-in.", bulk: false)
        ]
        let raw = try? await complete(ModelPrompts.labels(letters, language: "en"), purpose: "метки",
                                      precise: true, format: ModelPrompts.labelFormat(letters)).get()
        let labels = ModelPrompts.labels(in: raw ?? "", keys: ["m1", "m2"])
        let correct = labels["m1"] == .important && labels["m2"] == .notification
        let labelled = ProcessInfo.processInfo.systemUptime
        let prompt = ModelPrompts.summary(subject: "Meeting", from: "Anna",
                                          text: "The meeting was moved to Wednesday at 15:30.", language: "en", compact: true)
        let summary = try? await complete(prompt, purpose: "пересказ", precise: true).get()
        let time = ModelPrompts.summaryText(summary ?? "")?.contains("15:30") == true
        let end = ProcessInfo.processInfo.systemUptime
        DebugLog.write("проба времени, мс: письмо с загрузкой \(Int((checked - start) * 1000)), метки \(Int((labelled - checked) * 1000)), пересказ \(Int((end - labelled) * 1000))")
        let loaded = builtinLoaded
        let result = await chat([.init(.user, prompt)], purpose: "остановка") { [weak self] _ in
            self?.selectBackend(.ollama)
        }
        let cancelled: Bool
        if case .failure(let failure) = result { cancelled = failure.code == "cancelled" } else { cancelled = false }
        let switched = cancelled && loaded && backend == .ollama && !builtinLoaded
        selectBackend(.builtin)
        DebugLog.write("проба движка: проверка \(review), метки \(correct), пересказ \(time), переключение \(switched), файл \(builtinInstalled)")
    }
}
