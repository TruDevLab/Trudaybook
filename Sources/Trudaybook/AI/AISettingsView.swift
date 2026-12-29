import AppKit
import SwiftUI
import TrudaybookCore

struct AISettingsView: View {
    @ObservedObject var ai: LocalAI
    @ViewState private var removing: BuiltinModel?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            backendCard
            if ai.backend == .builtin {
                builtinCard
            } else {
                engineCard
                modelsCard
            }
            featuresCard
        }
        // Запуск Ollama извне виден по порту. Состояние встроенной модели
        // меняется в самом Trudaybook, опрашивать его в цикле не нужно.
        .task(id: ai.backend) {
            while !Task.isCancelled {
                await ai.refresh()
                guard ai.backend == .ollama else { return }
                try? await Task.sleep(for: .seconds(ai.isRunning ? 15 : 3))
            }
        }
    }

    private var backendCard: some View {
        SettingsCard(title: String(localized: "Движок"), icon: "cpu") {
            CapsulePicker("Движок", selection: Binding(get: { ai.backend }, set: ai.selectBackend),
                          values: [.builtin, .ollama]) { backend in
                if backend == .ollama { Text(verbatim: "Ollama") }
                else if ai.builtinAvailable { Text("Встроенный · рекомендуем") }
                else { Text("Встроенный") }
            }
            .disabled(changingFiles)
            if ai.backend == .builtin {
                SettingsHint(String(localized: "Trudaybook работает с текстом прямо на этом Mac. Запускать Ollama не нужно."))
            } else {
                SettingsHint(String(localized: "В Ollama можно выбрать другую местную модель, в том числе для работы с изображениями."))
            }
        }
    }

    private var changingFiles: Bool {
        if ai.importProgress != nil || ai.downloading != nil || ai.pulling != nil { return true }
        if case .installing(let step) = ai.engine {
            if case .failed = step { return false }
            return true
        }
        return false
    }

    // MARK: - Модели встроенного движка

    private var builtinCard: some View {
        let primary = BuiltinModel.primary.model
        let installed = ai.builtinModels.filter { $0.id != primary.id }
        return SettingsCard(title: String(localized: "Модель"), icon: "square.stack.3d.up") {
            if !ai.builtinAvailable {
                InlineNotice(String(localized: "В этой сборке встроенный движок недоступен. Выберите Ollama."))
            }
            if let progress = ai.importProgress {
                builtinProgress(progress)
            }
            if let error = ai.builtinError { InlineNotice(error) }
            builtinRow(primary)
            if ai.builtinAvailable, !ai.builtinModels.contains(primary) {
                if ai.builtinSource == nil {
                    downloadHint
                } else {
                    SettingsHint(String(localized: "Файл уже на этом Mac. Повторно скачивать его не нужно."))
                }
            }
            ForEach(installed) { model in
                Divider()
                builtinRow(model)
            }
            if ai.builtinAvailable {
                Divider()
                ownModelsHeader
            }
            if let current = ai.builtinModel, ai.builtinAvailable, ai.enabled {
                Divider()
                // Смена модели сбрасывает результат пробы предыдущего файла.
                BuiltinExampleView(ai: ai).id(current.id)
            }
        }
        .confirmationDialog("Удалить копию модели?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible, presenting: removing) { model in
            Button("Удалить", role: .destructive) { ai.removeBuiltin(model) }
            Button("Отмена", role: .cancel) {}
        } message: { model in
            Text("Trudaybook удалит только свою копию «\(model.name)». Остальные файлы останутся на месте.")
        }
    }

    private var downloadHint: some View {
        SettingsHint(String(localized: "По кнопке «Скачать» Trudaybook загрузит модель с huggingface.co."))
    }

    private var ownModelsHeader: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.md) {
                Text("Свои модели").font(.app(.text, weight: .semibold))
                Spacer(minLength: 0)
                Button("Выбрать файл GGUF…") { chooseModel() }
                    .disabled(changingFiles || ai.builtinBusy)
            }
            SettingsHint(String(localized: "Берите GGUF только из доверенных источников. При импорте Trudaybook проверит совместимость на этом Mac. Модель может ошибаться, сверяйте ответы с письмом."))
        }
    }

    private func builtinRow(_ model: BuiltinModel) -> some View {
        let installed = ai.builtinModels.contains { $0.id == model.id }
        let recommended = ai.builtinRecommended?.id == model.id
        let problem = ai.builtinProblem(for: model)
        let size = ByteCountFormatter.string(fromByteCount: model.bytes, countStyle: .file)
        return HStack(spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.sm) {
                    Text(verbatim: model.name).font(.app(.text, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle).help(model.name)
                    if recommended && ai.builtinAvailable {
                        Tag(text: String(localized: "Рекомендуем"), tint: Color.accentColor, size: .compact)
                    }
                }
                if let problem {
                    InlineNotice(problem).font(.app(.label))
                } else if model == BuiltinModel.primary.model {
                    let ram = ByteCountFormatter.string(fromByteCount: ai.minimumRAM(for: model), countStyle: .memory)
                    Text("От \(ram) памяти").font(.app(.label)).foregroundStyle(Palette.secondaryText)
                } else if installed {
                    // Два своих файла могут совпадать по имени.
                    Text(verbatim: "SHA-256 · " + String(model.id.prefix(10)))
                        .font(.app(.small).monospaced()).foregroundStyle(Palette.secondaryText)
                        .help(model.id)
                }
            }
            Spacer(minLength: 0)
            Text(size).font(.app(.label).monospacedDigit()).foregroundStyle(Palette.secondaryText).fixedSize()
            if installed {
                installedActions(model)
            } else if ai.builtinAvailable, model == BuiltinModel.primary.model {
                let source = ai.builtinSource
                let title = source == nil ? String(localized: "Скачать")
                    : source?.pathExtension == "gguf" ? String(localized: "Установить с диска")
                    : String(localized: "Импортировать из Ollama")
                let action = Button(title) {
                    if let source { ai.importModel(from: source) } else { ai.downloadBuiltin(model) }
                }
                .accessibilityValue(Text(verbatim: model.name))
                .fixedSize()
                .disabled(changingFiles || ai.builtinBusy || problem != nil)
                if recommended { action.buttonStyle(.borderedProminent) } else { action }
            }
        }
    }

    private func installedActions(_ model: BuiltinModel) -> some View {
        HStack(spacing: Space.sm) {
            if ai.builtinModel?.id == model.id {
                Tag(text: String(localized: "Выбрана"), symbol: "checkmark", tint: Palette.success, size: .compact)
            } else if ai.builtinAvailable {
                Button("Выбрать") { ai.selectBuiltin(model) }
                    .accessibilityValue(Text(verbatim: model.name))
            }
            Button(role: .destructive) { removing = model } label: {
                Image(systemName: "trash")
                    .frame(width: ControlMetrics.fieldHeight, height: ControlMetrics.fieldHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .labelHelp(String(localized: "Удалить копию «\(model.name)»"))
        }
        .fixedSize()
        .disabled(changingFiles || ai.builtinBusy)
    }

    private func builtinProgress(_ progress: Double) -> some View {
        HStack(spacing: Space.md) {
            if let model = ai.downloading {
                Text("Устанавливаю \(model.name)").lineLimit(1)
            } else {
                Text("Импорт модели")
            }
            ProgressView(value: progress)
            Text(progress.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
            Button("Отменить") { ai.cancelImport() }
        }
    }

    private func chooseModel() {
        let panel = NSOpenPanel()
        // У файла из кэша Ollama нет расширения. Тип и архитектуру проверяем по содержимому.
        panel.message = String(localized: "Выберите один файл GGUF с текстовой моделью для чата, например Qwen3 или Llama 3. Trudaybook проверит совместимость и сохранит свою копию.")
        panel.prompt = String(localized: "Импортировать")
        guard panel.runModal() == .OK, let url = panel.url, ai.backend == .builtin else { return }
        ai.importModel(from: url)
    }

    // MARK: - Ollama

    private var engineCard: some View {
        SettingsCard(title: "Ollama", icon: "cpu") {
            switch ai.engine {
            case .checking:
                HStack(spacing: Space.md) {
                    ProgressView().controlSize(.small)
                    Text("Проверяю Ollama…").foregroundStyle(Palette.secondaryText)
                }
            case .notInstalled:
                Text("Ollama не установлена.")
                HStack(spacing: Space.md) {
                    Button("Установить Ollama") { ai.installOllama() }
                        .buttonStyle(.borderedProminent)
                    Link("ollama.com", destination: OllamaInstaller.page)
                }
                SettingsHint(String(localized: "Бесплатный движок моделей: всё считается на этом Mac, письма в интернет не уходят. Скачается образ с ollama.com и ляжет в «Программы»."))
            case .installing(let step):
                installing(step)
            case .cliOnly:
                Text("Ollama из Homebrew не запущена.")
                SettingsHint(String(localized: "Выполните «ollama serve» или «brew services start ollama» в Терминале."))
            case .stopped:
                Text("Ollama установлена, но не запущена.")
                Button("Запустить Ollama") { ai.startOllama() }
                SettingsHint(String(localized: "Когда модель нужна, Trudaybook запускает Ollama сам."))
            case .starting:
                HStack(spacing: Space.md) {
                    ProgressView().controlSize(.small)
                    Text("Запускаю Ollama…").foregroundStyle(Palette.secondaryText)
                }
            case .running(let version):
                Label(version.isEmpty ? String(localized: "Ollama работает") : String(localized: "Ollama работает · \(version)"),
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Palette.successText)
            }
        }
    }

    @ViewBuilder
    private func installing(_ step: OllamaInstaller.Step) -> some View {
        switch step {
        case .downloading(let share):
            HStack(spacing: Space.md) {
                ProgressView(value: share).frame(maxWidth: 260)
                Text("Скачиваю \(Int(share * 100))%").monospacedDigit().foregroundStyle(Palette.secondaryText)
                Button("Отменить") { ai.cancelInstall() }
            }
        case .verifying:
            HStack(spacing: Space.md) {
                ProgressView().controlSize(.small)
                Text("Проверяю подпись…").foregroundStyle(Palette.secondaryText)
            }
        case .copying:
            HStack(spacing: Space.md) {
                ProgressView().controlSize(.small)
                Text("Кладу в «Программы»…").foregroundStyle(Palette.secondaryText)
            }
        case .failed(let reason):
            InlineNotice(reason)
            HStack(spacing: Space.md) {
                Button("Ещё раз") { ai.installOllama() }
                Link("ollama.com", destination: OllamaInstaller.page)
            }
        }
    }

    // MARK: - Модели

    private var machine: (ram: Int64, disk: Int64) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let free = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
        return (Int64(ProcessInfo.processInfo.physicalMemory), Int64(free))
    }

    private var modelsCard: some View {
        let machine = machine
        let advised = ai.recommended
        return SettingsCard(title: String(localized: "Модель"), icon: "square.stack.3d.up") {
            ForEach(Ollama.catalogue) { offer in
                offerRow(offer, advised: advised.tag == offer.tag, fit: Ollama.fit(offer, ram: machine.ram, freeDisk: machine.disk))
                if offer.id != Ollama.catalogue.last?.id { Divider() }
            }
            if let problem = ai.pullProblem {
                InlineNotice(String(localized: "Модель не скачалась: \(problem)"))
            }
            if !ai.localModels.isEmpty {
                Divider()
                HStack {
                    Text("Отвечает")
                    Spacer(minLength: Space.xl)
                    GlassPicker("", selection: $ai.selectedModel) {
                        Text("Подобрать самим").tag(String?.none)
                        ForEach(ai.localModels) { model in
                            Text(model.name).tag(Optional(model.name))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsHint(ai.activeModel.map { String(localized: "Сейчас отвечает \($0). Облачные модели Ollama не предлагаются: с ними письма ушли бы в интернет.") }
                             ?? String(localized: "Скачайте одну из моделей выше."))
            }
        }
        .disabled(!ai.isRunning && ai.engine != .stopped)
    }

    private func offerRow(_ offer: Ollama.Offer, advised: Bool, fit: Ollama.Fit) -> some View {
        let installed = ai.localModels.contains { Ollama.same($0.name, offer.tag) }
        let selected = ai.activeModel.map { Ollama.same($0, offer.tag) } ?? false
        return HStack(alignment: .firstTextBaseline, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.sm) {
                    Text(Self.title(offer.tier)).fontWeight(.semibold)
                    Text(offer.tag).font(.caption.monospaced()).foregroundStyle(Palette.secondaryText)
                    if selected {
                        Tag(text: String(localized: "Отвечает"), tint: Palette.success, size: .compact)
                    } else if advised {
                        Tag(text: String(localized: "Рекомендуем"), tint: Color.accentColor, size: .compact)
                    }
                }
                Text(Self.detail(offer.tier)).font(.caption).foregroundStyle(Palette.secondaryText)
                if !installed, let warning = Self.warning(fit) {
                    Text(warning).font(.caption).foregroundStyle(Palette.warningText)
                }
            }
            Spacer(minLength: Space.md)
            Text(ByteCountFormatter.string(fromByteCount: offer.bytes, countStyle: .file))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Palette.secondaryText)
            action(offer, installed: installed, selected: selected, fit: fit)
                .frame(minWidth: 110, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func action(_ offer: Ollama.Offer, installed: Bool, selected: Bool, fit: Ollama.Fit) -> some View {
        if let pulling = ai.pulling, Ollama.same(pulling.tag, offer.tag) {
            ProgressView(value: pulling.share).frame(width: 110)
        } else if installed {
            if selected {
                Image(systemName: "checkmark").foregroundStyle(Palette.successText)
            } else {
                // Скачанную даём выбрать и тогда, когда порог не сошёлся:
                // человек знает про свою машину больше нас.
                Button("Выбрать") { ai.selectedModel = offer.tag }
            }
        } else if case .needsRAM = fit {
            Text("не по силам").font(.caption).foregroundStyle(.tertiary)
        } else {
            Button("Скачать") { ai.pull(offer.tag) }
                .disabled(ai.pulling != nil)
        }
    }

    static func title(_ tier: Ollama.Offer.Tier) -> String {
        switch tier {
        case .light: String(localized: "Лёгкая")
        case .powerful: String(localized: "Мощная")
        }
    }

    static func detail(_ tier: Ollama.Offer.Tier) -> String {
        switch tier {
        case .light: String(localized: "Отвечает сразу, но в длинных письмах ошибается чаще.")
        case .powerful: String(localized: "Пишет по-русски чище всех. Нужен запас памяти.")
        }
    }

    static func warning(_ fit: Ollama.Fit) -> String? {
        switch fit {
        case .fits: return nil
        case .needsRAM(let ram):
            return String(localized: "Нужно \(ByteCountFormatter.string(fromByteCount: ram, countStyle: .memory)) памяти")
        case .needsDisk(let short):
            return String(localized: "Не хватает \(ByteCountFormatter.string(fromByteCount: short, countStyle: .file)) на диске")
        }
    }

    // MARK: - Что делает ИИ

    private var featuresCard: some View {
        SettingsCard(title: String(localized: "ИИ в Trudaybook"), icon: "sparkles") {
            Toggle("Пересказ, метки, шаблон ответа, повестка и чат", isOn: $ai.enabled)
            Toggle("Размечать новые письма сами", isOn: $ai.autoLabel)
                .padding(.leading, Space.section)
                .disabled(!ai.enabled)
            VStack(alignment: .leading, spacing: Space.sm) {
                Toggle("Подсказывать продолжение письма при вводе", isOn: $ai.typingSuggestions)
                    .disabled(!ai.enabled)
                SettingsHint(String(localized: "После паузы модель предложит продолжение по тексту письма и переписке на этом Mac. Tab добавляет по одному слову, Esc скрывает подсказку."))
            }
            .id(String(localized: "Подсказывать продолжение письма при вводе"))
            .padding(.leading, Space.section)
            SettingsHint(String(localized: "Отвечает только модель на этом Mac — письма и заметки в интернет не уходят. Отправить письмо или создать встречу ИИ может только после вашего подтверждения."))
        }
        .toggleStyle(GlassCheckboxStyle())
    }
}

private struct BuiltinExampleView: View {
    @ObservedObject var ai: LocalAI
    @ViewState private var checking = false
    @ViewState private var outcome: (passed: Bool, message: String)?

    var body: some View {
        let sample = LocalAI.builtinExample
        VStack(alignment: .leading, spacing: Space.md) {
            SettingsHint(String(localized: "«\(sample.question)» — «\(sample.draft)»"))
            HStack(spacing: Space.md) {
                if checking {
                    ProgressView().controlSize(.small)
                    Text("Проверяю письмо…")
                    Button("Остановить") { checking = false }
                } else {
                    Button("Проверить на примере") {
                        outcome = nil
                        checking = true
                    }
                    .disabled(ai.builtinBusy || ai.importProgress != nil)
                }
                Spacer(minLength: 0)
                if ai.builtinLoaded {
                    Button("Выгрузить из памяти") { ai.unloadBuiltin() }
                        .disabled(ai.builtinBusy || checking)
                } else if ai.builtinBusy {
                    Tag(text: String(localized: "Загружается…"), tint: Color.accentColor)
                }
            }
            if let outcome {
                if outcome.passed {
                    Label(outcome.message, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Palette.successText)
                } else {
                    InlineNotice(outcome.message)
                }
            }
        }
        // SwiftUI отменяет запрос и при остановке, и при уходе с вкладки
        // или смене движка. Просроченный ответ в новую проверку не попадёт.
        .task(id: checking) {
            guard checking, !Task.isCancelled else { return }
            let modelID = ai.builtinModel?.id
            let started = ProcessInfo.processInfo.systemUptime
            let result = await ai.checkBuiltinExample()
            guard !Task.isCancelled, checking, ai.backend == .builtin, ai.enabled, modelID == ai.builtinModel?.id else { return }
            let seconds = (ProcessInfo.processInfo.systemUptime - started).formatted(.number.precision(.fractionLength(1)))
            switch result {
            case .success(true):
                outcome = (true, String(localized: "Модель заметила, что исполнитель указан, а срок пропущен. Время проверки — \(seconds) с."))
            case .success(false):
                outcome = (false, String(localized: "Модель ответила за \(seconds) с, но не распознала, что исполнитель указан, а срок пропущен."))
            case .failure(let failure):
                outcome = (false, failure.message)
            }
            checking = false
        }
        .onDisappear { checking = false }
    }
}

extension LocalAI {
    fileprivate static var builtinExample: (question: String, draft: String) {
        (String(localized: "Кто ведёт проект и когда будет готов макет?"), String(localized: "Проект ведёт Анна."))
    }

    /// Используем те же проверки цитат и пропущенных вопросов, что в редакторе.
    func checkBuiltinExample() async -> Result<Bool, Failure> {
        guard backend == .builtin else {
            return .failure(Failure(code: "unavailable", message: String(localized: "Для проверки выберите встроенный движок.")))
        }
        let sample = Self.builtinExample
        let questions = MailReview.questions(in: sample.question)
        let answer = await chat(MailReview.prompt(questions: questions, draft: sample.draft, clarifyDeferral: clarifyReview),
                                purpose: "проверка письма", temperature: 0,
                                format: MailReview.format(count: questions.count))
        return answer.map {
            MailReview.matches($0, questions: questions, draft: sample.draft).map(\.coverage) == [.answered, .missing]
        }
    }
}
