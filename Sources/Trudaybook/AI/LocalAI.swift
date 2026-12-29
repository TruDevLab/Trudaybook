import AppKit
import Foundation
import TrudaybookCore

/// Местная модель для всего ИИ в приложении: пересказ писем, метки, шаблон
/// ответа, повестка и итоги по заметкам, чат с ассистентом.
///
/// Встроенная служба и Ollama работают на этом Mac. Движок выбирает
/// человек: повторять запрос через другой движок при ошибке нельзя.
///
/// Просьбы — по одной: модель на машине одна, и две разом только замедлили
/// бы обе. Текст писем и заметок в журнал не пишется — только вид просьбы,
/// модель и время.
@MainActor
final class LocalAI: ObservableObject {
    enum Engine: Equatable {
        case checking
        case notInstalled
        /// Утилита Homebrew без приложения: запускает её человек (`ollama serve`).
        case cliOnly
        case stopped
        case starting
        case installing(OllamaInstaller.Step)
        case running(version: String)
    }

    struct Failure: Error, Equatable {
        let code: String
        let message: String
    }

    @Published private(set) var backend: AIBackend
    @Published private(set) var builtinModels: [BuiltinModel] = []
    @Published private(set) var builtinModel: BuiltinModel?
    @Published private(set) var downloading: BuiltinModel?
    @Published private(set) var builtinSource: URL?
    private var rejectedSources: Set<URL> = []
    @Published private var freeSpace: Int64 = 0
    private var builtinID: String?
    private var importToken: UUID?
    @Published private(set) var builtinLoaded = false
    @Published private(set) var builtinBusy = false
    @Published private(set) var importProgress: Double?
    @Published private(set) var builtinError: String?
    let builtinAvailable = BuiltinClient.available
    private let builtin = BuiltinClient()
    private var importing: Task<BuiltinModel, Error>?
    private var idle: Task<Void, Never>?
    private var pressure: DispatchSourceMemoryPressure?
    private(set) var generation = 0
    private var requests: [UUID: Task<Result<String, Failure>, Never>] = [:]
    private var preparing: Task<Void, Never>?
    private var waiting: (id: UUID, continuation: CheckedContinuation<Bool, Never>)?
    private var suggestion: Task<String?, Never>?
    private var typingAttempt: UUID?
    var onBackendChange: (() -> Void)?

    @Published private(set) var engine: Engine = .checking
    @Published private(set) var installed: [Ollama.InstalledModel] = []
    /// Что качается сейчас и сколько.
    @Published private(set) var pulling: (tag: String, share: Double)?
    @Published private(set) var pullProblem: String?

    /// Всё ИИ в приложении — выключателем.
    @Published var enabled: Bool {
        didSet {
            save(enabled, "aiEnabled")
            if !enabled { cancelRequests() }
        }
    }
    /// Метки для «Не разобрано» — сами, не чаще раза в десять минут.
    @Published var autoLabel: Bool { didSet { save(autoLabel, "aiAutoLabel") } }
    @Published var typingSuggestions: Bool {
        didSet {
            save(typingSuggestions, "aiTypingSuggestions")
            if !typingSuggestions {
                stopSuggesting()
                if preparing != nil, requests.isEmpty { cancelRequests() }
            }
        }
    }
    /// Выбранная модель; `nil` — подобрать самим (`Ollama.choose`).
    @Published var selectedModel: String? {
        didSet {
            if backend == .ollama, oldValue != selectedModel { stopSuggesting() }
            if !demo { UserDefaults.standard.set(selectedModel, forKey: "aiModel") }
        }
    }

    private let client = OllamaClient()
    private let demo: Bool
    private var installer: OllamaInstaller?
    private var queue: Task<Void, Never>?

    init(demo: Bool) {
        self.demo = demo
        let defaults = UserDefaults.standard
        builtinID = defaults.string(forKey: "aiBuiltinModel")
        backend = AIBackend.initial(saved: defaults.string(forKey: "aiBackend"))
        enabled = defaults.object(forKey: "aiEnabled") as? Bool ?? true
        typingSuggestions = defaults.bool(forKey: "aiTypingSuggestions")
        // Прежняя настройка автометок была у связи с Trunook.
        autoLabel = defaults.object(forKey: "aiAutoLabel") as? Bool
            ?? defaults.object(forKey: "trunookAutoLabel") as? Bool ?? true
        selectedModel = defaults.string(forKey: "aiModel")
        if backend == .builtin { refreshBuiltin() }
        builtin.onDisconnect = { [weak self] in self?.builtinLoaded = false }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, self.backend == .builtin else { return }
            self.unloadBuiltin()
        }
        pressure = source
        source.resume()
    }

    private func save(_ value: Bool, _ key: String) {
        if !demo { UserDefaults.standard.set(value, forKey: key) }
    }

    // MARK: - Состояние

    /// Какой моделью отвечать сейчас.
    var activeModel: String? {
        if backend == .builtin { return builtinAvailable ? builtinModel?.name : nil }
        return Ollama.choose(selected: selectedModel, installed: installed, recommended: recommended)
    }

    /// Место на томе сверяем при обновлении моделей. SwiftUI запрашивает
    /// activeModel при каждом изменении письма, в том числе во время набора.
    var recommended: Ollama.Offer {
        Ollama.recommended(ram: memory, freeDisk: freeSpace)
    }

    var isRunning: Bool {
        if backend == .builtin { return builtinLoaded }
        if case .running = engine { return true }
        return false
    }

    /// Местные модели — для выбора в настройках и в чате.
    var localModels: [Ollama.InstalledModel] { backend == .builtin ? [] : installed.filter(\.canChatLocally) }

    /// Почему спросить модель нельзя — одной фразой для места, где спросили.
    /// `nil` — можно (или движок можно поднять сам: `ensureRunning`).
    var problem: String? {
        guard enabled else { return String(localized: "ИИ выключен в Настройках → ИИ.") }
        if backend == .builtin {
            guard builtinAvailable else { return String(localized: "В этой сборке встроенный движок недоступен. Выберите Ollama.") }
            if importProgress != nil { return String(localized: "Идёт установка модели. Дождитесь окончания проверки.") }
            return builtinInstalled ? nil : String(localized: "Выберите местную модель в Настройках → ИИ.")
        }
        switch engine {
        case .notInstalled: return String(localized: "Нужна Ollama — установите её в Настройках → ИИ.")
        case .cliOnly: return String(localized: "Ollama не запущена — выполните «ollama serve» в Терминале.")
        case .installing: return String(localized: "Ollama ещё устанавливается.")
        case .running where activeModel == nil:
            return String(localized: "Нет местной модели — скачайте рекомендованную в Настройках → ИИ.")
        default: return nil
        }
    }

    /// Порт, потом бандл: работающий движок не трогаем, откуда бы он ни был.
    func refresh() async {
        if backend == .builtin { refreshBuiltin(); return }
        if case .installing = engine { return }
        let revision = generation
        if let version = await client.version() {
            guard generation == revision, !Task.isCancelled else { return }
            let models = try? await client.models()
            guard generation == revision, !Task.isCancelled else { return }
            refreshCapacity()
            engine = .running(version: version)
            installed = models ?? installed
            return
        }
        guard generation == revision, !Task.isCancelled else { return }
        installed = []
        switch OllamaInstaller.find() {
        case .app?: engine = .stopped
        case .cli?: engine = .cliOnly
        case nil: engine = .notInstalled
        }
    }

    /// Поднять установленную Ollama, если она не запущена: открыть приложение
    /// без вывода вперёд и ждать порт до полуминуты.
    @discardableResult
    func ensureRunning() async -> Bool {
        guard backend == .ollama, !Task.isCancelled else { return false }
        if isRunning { return true }
        await refresh()
        guard backend == .ollama, !Task.isCancelled else { return false }
        if isRunning { return true }
        guard engine == .stopped, case .app(let bundle)? = OllamaInstaller.find() else { return false }
        return await start(bundle, activates: false)
    }

    func startOllama() {
        guard backend == .ollama else { return }
        guard case .app(let bundle)? = OllamaInstaller.find() else { return }
        Task { await start(bundle, activates: true) }
    }

    private func start(_ bundle: URL, activates: Bool) async -> Bool {
        guard backend == .ollama, !Task.isCancelled else { return false }
        let revision = generation
        engine = .starting
        DebugLog.write("ИИ: запускаем Ollama")
        guard await OllamaInstaller.launch(bundle, activates: activates) else {
            if revision == generation { engine = .stopped }
            return false
        }
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(500))
            guard revision == generation, !Task.isCancelled else { return false }
            if await client.version() != nil { break }
        }
        guard revision == generation, !Task.isCancelled else { return false }
        await refresh()
        guard revision == generation, !Task.isCancelled else { return false }
        if !isRunning { engine = .stopped }
        return isRunning
    }

    // MARK: - Установка Ollama и моделей

    func installOllama() {
        guard backend == .ollama, installer == nil else { return }
        let installer = OllamaInstaller()
        self.installer = installer
        DebugLog.write("ИИ: ставим Ollama с ollama.com")
        Task { [self, installer] in
            let bundle = await installer.install { [weak self, weak installer] step in
                guard let self, let installer, self.installer === installer else { return }
                self.engine = .installing(step)
            }
            guard self.installer === installer else { return }
            self.installer = nil
            if let bundle {
                // Первый запуск — с окном: Ollama спрашивает своё, и спрятанное окно было бы тупиком.
                _ = await start(bundle, activates: true)
            } else if case .installing(.failed) = engine {
                // Причина остаётся на экране, пока не нажмут ещё раз.
            } else {
                await refresh()
            }
        }
    }

    func cancelInstall() {
        installer?.cancel()
        installer = nil
        engine = .checking
        Task { await refresh() }
    }

    /// Скачать модель. Одна за раз: две загрузки разом делят канал и место.
    func pull(_ tag: String) {
        guard backend == .ollama, pulling == nil, !Ollama.isCloudModel(tag) else { return }
        pulling = (tag, 0)
        pullProblem = nil
        DebugLog.write("ИИ: качаем модель \(tag)")
        Task {
            guard await ensureRunning() else {
                pulling = nil
                pullProblem = String(localized: "Ollama не запущена.")
                return
            }
            do {
                try await client.pull(tag) { [weak self] share in self?.pulling = (tag, share) }
                DebugLog.write("ИИ: модель \(tag) скачана")
                if selectedModel == nil { selectedModel = tag }
            } catch {
                DebugLog.write("ИИ: модель \(tag) не скачалась — \(error.localizedDescription)")
                pullProblem = error.localizedDescription
            }
            pulling = nil
            await refresh()
        }
    }

    // MARK: - Движок и местный файл

    func selectBackend(_ choice: AIBackend) {
        guard choice != backend, importing == nil, installer == nil, pulling == nil else { return }
        cancelRequests()
        backend = choice
        if !demo { UserDefaults.standard.set(choice.rawValue, forKey: "aiBackend") }
        builtinError = nil
        capabilityCache.removeAll()
        installed = []
        engine = .checking
        if choice == .builtin { refreshBuiltin() }
        onBackendChange?()
    }

    private func cancelRequests() {
        generation &+= 1
        stopSuggesting()
        preparing?.cancel()
        preparing = nil
        for task in requests.values { task.cancel() }
        idle?.cancel()
        builtin.unload()
    }

    func unloadBuiltin() {
        guard backend == .builtin else { return }
        cancelRequests()
    }

    var builtinInstalled: Bool { builtinModel != nil }

    /// Уточнение про отложенный ответ и смену темы проверено на штатной модели.
    var clarifyReview: Bool {
        backend == .builtin && builtinModel == BuiltinModel.primary.model
    }

    private func refreshBuiltin() {
        let store = BuiltinModelStore(demo: demo)
        let installed = store.installed
        let models = (installed ? [BuiltinModel.primary.model] : []) + BuiltinModelStore.customModels(demo: demo)
        let selected = BuiltinModel.choose(id: builtinID, installed: models)
        if builtinModel != selected {
            if builtinModel != nil { unloadBuiltin() }
            builtinModel = selected
        }
        if models != builtinModels { builtinModels = models }
        let found = installed ? nil : [store.cachedSource, store.ollamaSource].compactMap { $0 }.first {
            !rejectedSources.contains($0)
        }
        if builtinSource != found { builtinSource = found }
        refreshCapacity()
    }

    private var memory: Int64 { Int64(ProcessInfo.processInfo.physicalMemory) }

    private func refreshCapacity() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let capacity = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
        if capacity != freeSpace { freeSpace = capacity }
    }

    var builtinRecommended: BuiltinModel? {
        BuiltinModel.recommendation(ram: memory, disk: freeSpace,
                                    needsDownload: needsDownload(BuiltinModel.primary.model))
    }

    private func needsDownload(_ model: BuiltinModel) -> Bool {
        model == BuiltinModel.primary.model && !builtinModels.contains(model) && builtinSource == nil
    }

    func minimumRAM(for model: BuiltinModel) -> Int64 {
        if model == BuiltinModel.primary.model { return BuiltinModel.primary.minimumRAM }
        // Для своих моделей точное потребление зависит от архитектуры и окна.
        // Подсказываем, когда после весов остаётся меньше 4 ГиБ.
        return min(model.bytes, Int64.max - (4 << 30)) + (4 << 30)
    }

    func builtinProblem(for model: BuiltinModel) -> String? {
        let minimum = minimumRAM(for: model)
        if memory < minimum {
            return String(localized: "Нужно \(ByteCountFormatter.string(fromByteCount: minimum, countStyle: .memory)) памяти")
        }
        if needsDownload(model) {
            let needed = model.bytes + Ollama.diskReserve
            if freeSpace < needed {
                return String(localized: "Не хватает \(ByteCountFormatter.string(fromByteCount: needed - freeSpace, countStyle: .file)) на диске")
            }
        }
        return nil
    }

    func selectBuiltin(_ model: BuiltinModel) {
        guard backend == .builtin, builtinAvailable, importing == nil, builtinModels.contains(model) else { return }
        guard builtinModel != model || builtinID != model.id else { return }
        unloadBuiltin()
        builtinError = nil
        builtinID = model.id
        if !demo { UserDefaults.standard.set(model.id, forKey: "aiBuiltinModel") }
        builtinModel = model
        onBackendChange?()
    }

    func downloadBuiltin(_ model: BuiltinModel) {
        guard model == BuiltinModel.primary.model, !builtinModels.contains(model) else { return }
        refreshCapacity()
        if let problem = builtinProblem(for: model) { builtinError = problem; return }
        installBuiltin(download: model) { [demo] progress in
            try await BuiltinModelDownload.install(model, demo: demo, progress: progress)
            return model
        }
    }

    func importModel(from url: URL) {
        // У известного файла из кэша Ollama уже есть доверенная сумма.
        // Если его подменили, нельзя автоматически принять его как свою модель.
        let known = builtinSource == url ? BuiltinModel.primary.model : nil
        installBuiltin(download: nil, localSource: known == nil ? nil : url) { [demo] progress in
            if let known {
                try BuiltinModelStore(demo: demo, model: known).install(from: url, progress: progress)
                return known
            }
            return try await BuiltinModelStore.importCustom(from: url, demo: demo, progress: progress) { file in
                try await BuiltinClient.inspect(file)
            }
        }
    }

    private func installBuiltin(download: BuiltinModel?, localSource: URL? = nil,
                                operation: @escaping @Sendable (@escaping @Sendable (Double) -> Void) async throws -> BuiltinModel) {
        guard backend == .builtin, builtinAvailable, !builtinBusy, importing == nil else { return }
        unloadBuiltin()
        builtinError = nil
        importProgress = 0
        downloading = download
        let token = UUID()
        importToken = token
        let job = Task.detached(priority: .userInitiated) { [weak self] in
            try await operation { [weak self] value in
                Task { @MainActor [weak self] in
                    guard let self, self.importToken == token, let last = self.importProgress, value >= last + 0.005 else { return }
                    self.importProgress = value
                }
            }
        }
        importing = job
        Task {
            let result = await job.result
            importToken = nil
            importing = nil
            downloading = nil
            importProgress = nil
            // Повреждённая копия в кэше не должна блокировать повторную загрузку.
            if let localSource, case .failure(let error) = result,
               (error as? BuiltinModelStore.Failure) == .unsupported { rejectedSources.insert(localSource) }
            refreshBuiltin()
            switch result {
            case .success(let model):
                if let installed = builtinModels.first(where: { $0.id == model.id }) { selectBuiltin(installed) }
                else { builtinError = Self.fileProblem(BuiltinModelStore.Failure.missing) }
            case .failure(let error):
                if !job.isCancelled { builtinError = Self.fileProblem(error) }
            }
        }
    }

    func cancelImport() { importing?.cancel() }

    func removeBuiltin(_ model: BuiltinModel) {
        guard backend == .builtin, !builtinBusy, importing == nil, builtinModels.contains(model) else { return }
        let selected = model == builtinModel
        if selected { unloadBuiltin() }
        builtinError = nil
        do {
            try BuiltinModelStore(demo: demo, model: model).remove()
            if selected {
                // Удаление активной модели не даёт разрешения посылать
                // данные другой, даже если на диске остался только один файл.
                builtinID = ""
                if !demo { UserDefaults.standard.set("", forKey: "aiBuiltinModel") }
                onBackendChange?()
            }
        } catch { builtinError = Self.fileProblem(error) }
        refreshBuiltin()
    }

    private static func fileProblem(_ error: Error) -> String {
        switch error {
        case BuiltinModelStore.Failure.unsupported, BuiltinModelDownload.Failure.size:
            return String(localized: "Не удалось проверить файл GGUF. Проверьте его версию и целостность.")
        case BuiltinModelStore.Failure.disk:
            return String(localized: "Не хватает места для копии модели. Освободите место и повторите попытку.")
        case BuiltinModelStore.Failure.missing:
            return String(localized: "Файл модели не найден. Импортируйте его заново.")
        case is BuiltinModelDownload.Failure, is URLError:
            return String(localized: "Не удалось скачать модель с Hugging Face. Проверьте соединение и повторите попытку.")
        case InferenceFailure.unavailable:
            return String(localized: "Не удалось запустить встроенную модель с Metal. Освободите память и повторите попытку.")
        case is InferenceFailure:
            return String(localized: "Эта модель не поддерживается. Выберите один совместимый файл GGUF с текстовой моделью для чата.")
        default:
            return String(localized: "Нет доступа к файлу модели или папке для импорта.")
        }
    }

    private func scheduleUnload() {
        idle?.cancel()
        guard builtinLoaded else { return }
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            if !Task.isCancelled { self?.unloadBuiltin() }
        }
    }

    private func runBuiltin(_ messages: [Ollama.Message], purpose: String, temperature: Double?,
                            format: [String: Any]?, onText: (@MainActor @Sendable (String) -> Void)?) async -> Result<String, Failure> {
        if let problem { return .failure(Failure(code: "noModel", message: problem)) }
        guard messages.allSatisfy({ $0.images.isEmpty }) else {
            return .failure(Failure(code: "vision", message: String(localized: "Встроенный движок работает только с текстом. Уберите изображение.")))
        }
        idle?.cancel()
        builtinBusy = true
        defer {
            builtinBusy = false
            scheduleUnload()
        }
        do {
            let input = InferenceRequest(messages: messages.map { InferenceMessage(role: $0.role.rawValue, text: $0.content) },
                                         temperature: temperature, grammar: try format.map(InferenceGrammar.make),
                                         maxTokens: Ollama.answerTokens)
            guard let model = builtinModel else { throw BuiltinModelStore.Failure.missing }
            let store = BuiltinModelStore(demo: demo, model: model)
            // Имя своего файла может содержать персональные сведения.
            let label = model == BuiltinModel.primary.model ? model.name : "GGUF"
            DebugLog.write("ИИ: \(purpose) — \(label)")
            let text = try await builtin.generate(input, store: store, onText: onText)
            try Task.checkCancellation()
            builtinLoaded = true
            return .success(text)
        } catch {
            builtin.unload()
            if Task.isCancelled || error is CancellationError { return Self.stopped }
            let message: String
            switch error {
            case is BuiltinModelStore.Failure:
                refreshBuiltin()
                message = Self.fileProblem(error)
                builtinError = message
            case InferenceFailure.context:
                message = String(localized: "Текст не помещается в контекст модели. Сократите запрос или уберите вложения.")
            case InferenceFailure.truncated:
                message = String(localized: "Модель не закончила ответ. Попробуйте запросить более короткий текст.")
            case InferenceFailure.load, InferenceFailure.unavailable:
                message = String(localized: "Не удалось запустить встроенную модель с Metal. Освободите память и повторите попытку.")
            default:
                message = String(localized: "Встроенная модель не смогла завершить запрос.")
            }
            DebugLog.write("ИИ: отказ встроенного движка — \((error as? InferenceFailure)?.rawValue ?? "local")")
            return .failure(Failure(code: "builtin", message: message))
        }
    }

    private static var stopped: Result<String, Failure> {
        .failure(Failure(code: "cancelled", message: String(localized: "Остановлено.")))
    }

    // MARK: - Подсказки при наборе письма

    private func finishWaiting(_ ready: Bool) {
        let pending = waiting
        waiting = nil
        pending?.continuation.resume(returning: ready)
    }

    private func stopSuggesting() {
        typingAttempt = nil
        finishWaiting(false)
        suggestion?.cancel()
    }

    /// Пока проверяются гигабайты весов, ждёт только последняя версия абзаца.
    /// Новая буква отменяет ожидание, а общая загрузка пригодится следующему
    /// запросу. Смена модели и выключение ИИ прерывают и саму загрузку.
    private func prepareForTyping(_ model: BuiltinModel) async -> Bool {
        if preparing == nil {
            let store = BuiltinModelStore(demo: demo, model: model)
            let work = Task(priority: .utility) { [self] in
                do {
                    try await builtin.prepare(store: store)
                    guard !Task.isCancelled else { return }
                    builtinLoaded = true
                    scheduleUnload()
                } catch {
                    guard !Task.isCancelled else { return }
                    builtin.unload()
                }
                preparing = nil
                finishWaiting(builtinLoaded)
            }
            preparing = work
            queue = work
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { pending in
                finishWaiting(false)
                waiting = (id, pending)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if self?.waiting?.id == id { self?.finishWaiting(false) }
            }
        }
    }

    /// Пропускаем паузу в наборе, если уже есть обычная просьба. В журнал
    /// не попадают ни текст, ни события набора. Ollama сами не запускаем.
    func suggestContinuation(_ prompt: String) async -> String? {
        guard !Task.isCancelled, enabled, typingSuggestions, !prompt.isEmpty,
              requests.isEmpty, problem == nil else { return nil }
        let previous = suggestion
        if let previous, !previous.isCancelled { return nil }
        let revision = generation
        let attempt = UUID()
        typingAttempt = attempt
        // Metal может ещё заканчивать обработку порции токенов. Не теряем
        // последнюю паузу в наборе, пока служба подтверждает отмену.
        if let previous {
            _ = await previous.value
            guard !Task.isCancelled, typingAttempt == attempt, revision == generation,
                  requests.isEmpty, suggestion == nil else { return nil }
        }
        if backend == .builtin, !builtinLoaded {
            guard let model = builtinModel, await prepareForTyping(model) else { return nil }
        }
        guard !Task.isCancelled, typingAttempt == attempt, revision == generation, enabled, typingSuggestions,
              requests.isEmpty, suggestion == nil else { return nil }
        let work = Task<String?, Never>(priority: .utility) { [self] in
            // Очищаем до возврата из work, чтобы ожидающая пауза уже видела
            // свободный движок, а предыдущий вызов не затёр её задачу.
            defer { suggestion = nil }
            guard !Task.isCancelled, typingAttempt == attempt, revision == generation else { return nil }
            if backend == .builtin {
                guard builtinLoaded, let model = builtinModel else { return nil }
                idle?.cancel()
                defer { scheduleUnload() }
                let input = InferenceRequest(messages: [InferenceMessage(role: "user", text: prompt)],
                                             temperature: Self.preciseTemperature, grammar: nil,
                                             maxTokens: Ollama.suggestionTokens)
                do {
                    return try await builtin.generate(input, store: BuiltinModelStore(demo: demo, model: model),
                                                      forTyping: true, onText: nil)
                } catch InferenceFailure.unavailable {
                    if revision == generation { builtin.unload() }
                    return nil
                } catch { return nil }
            }
            guard isRunning, let model = activeModel,
                  selectedModel.map({ Ollama.same($0, model) }) ?? true else { return nil }
            // Список в настройках мог устареть, пока окно письма открыто.
            // До автоматической отправки текста перепроверяем местный тег.
            guard let listed = try? await client.models(), !Task.isCancelled,
                  listed.contains(where: { $0.name == model && $0.canChatLocally && $0.bytes > 0 }) else { return nil }
            let text = try? await client.chat(model: model, messages: [.init(.user, prompt)],
                                              temperature: Self.preciseTemperature, forTyping: true)
            return isRunning && model == activeModel ? text : nil
        }
        suggestion = work
        queue = Task { _ = await work.value }
        return await withTaskCancellationHandler {
            let text = await work.value
            guard !Task.isCancelled, !work.isCancelled, typingAttempt == attempt, generation == revision,
                  enabled, typingSuggestions else { return nil }
            return text
        } onCancel: { work.cancel() }
    }

    // MARK: - Просьбы

    /// Разовая просьба: промт → ответ. `precise` — пересказ и разбор без
    /// домыслов: почти нулевая «температура».
    func complete(_ prompt: String, purpose: String, precise: Bool = false, format: [String: Any]? = nil) async -> Result<String, Failure> {
        await chat([Ollama.Message(.user, prompt)], purpose: purpose, temperature: precise ? Self.preciseTemperature : nil, format: format)
    }

    static let preciseTemperature = 0.1

    /// Разговор: история целиком. `onText` — ответ по мере написания.
    func chat(_ messages: [Ollama.Message], model: String? = nil, purpose: String, temperature: Double? = nil,
              format: [String: Any]? = nil,
              onText: (@MainActor @Sendable (String) -> Void)? = nil) async -> Result<String, Failure> {
        guard enabled else { return .failure(Failure(code: "disabled", message: problem ?? "")) }
        stopSuggesting()
        let revision = generation
        let requested = model ?? selectedModel
        // Очередь: следующая просьба ждёт, пока модель ответит на предыдущую.
        let previous = queue
        let work = Task<Result<String, Failure>, Never> { [self] in
            await previous?.value
            guard !Task.isCancelled, revision == generation, enabled else { return Self.stopped }
            let result: Result<String, Failure>
            let receive: @MainActor @Sendable (String) -> Void = { [weak self] text in
                if self?.generation == revision { onText?(text) }
            }
            if backend == .builtin {
                result = await runBuiltin(messages, purpose: purpose, temperature: temperature, format: format,
                                          onText: onText == nil ? nil : receive)
            } else {
                result = await run(messages, model: requested, purpose: purpose, temperature: temperature,
                                   format: format, onText: onText == nil ? nil : receive)
            }
            return !Task.isCancelled && revision == generation ? result : Self.stopped
        }
        let token = UUID()
        requests[token] = work
        defer { requests[token] = nil }
        queue = Task { _ = await work.value }
        // Отмену («Остановить» в чате) — дальше, в саму просьбу: без этого
        // отменялось только ожидание, а модель дописывала ответ до конца.
        return await withTaskCancellationHandler {
            let result = await work.value
            guard !Task.isCancelled, generation == revision else { return Self.stopped }
            return result
        } onCancel: {
            work.cancel()
        }
    }

    /// Что умеет модель (`vision` — видит картинки). Спрашиваем раз на модель.
    func capabilities(of requested: String?) async -> Set<String> {
        guard backend == .ollama, isRunning,
              let model = Ollama.choose(selected: requested ?? selectedModel, installed: installed, recommended: recommended)
        else { return [] }
        if let known = capabilityCache[model] { return known }
        let found = await client.capabilities(of: model)
        guard backend == .ollama else { return [] }
        capabilityCache[model] = found
        return found
    }

    private var capabilityCache: [String: Set<String>] = [:]

    private func run(_ messages: [Ollama.Message], model requested: String?, purpose: String, temperature: Double?,
                     format: [String: Any]?,
                     onText: (@MainActor @Sendable (String) -> Void)?) async -> Result<String, Failure> {
        guard await ensureRunning() else {
            return .failure(Failure(code: "offline", message: problem ?? String(localized: "Ollama не запущена.")))
        }
        // Названная модель — только скачанная и местная: облачная `…-cloud`
        // отвечала бы с того же адреса, но из интернета.
        let model = Ollama.choose(selected: requested, installed: installed, recommended: recommended)
        guard let model else {
            return .failure(Failure(code: "noModel", message: problem
                ?? String(localized: "Нет местной модели — скачайте рекомендованную в Настройках → ИИ.")))
        }
        let started = Date()
        DebugLog.write("ИИ: \(purpose) — \(model)")
        do {
            try Task.checkCancellation()
            let text = try await client.chat(model: model, messages: messages, temperature: temperature, format: format, onText: onText)
            DebugLog.write("ИИ: \(purpose) готово за \(Int(Date().timeIntervalSince(started))) с")
            return .success(text)
        } catch where error is CancellationError || Task.isCancelled || (error as? URLError)?.code == .cancelled {
            DebugLog.write("ИИ: \(purpose) — остановлено")
            return .failure(Failure(code: "cancelled", message: String(localized: "Остановлено.")))
        } catch let failure as OllamaClient.Failure {
            if failure == .offline { await refresh() }
            DebugLog.write("ИИ: \(purpose) — модель не ответила")
            return .failure(Failure(code: failure == .offline ? "offline" : "server",
                                    message: failure.errorDescription ?? ""))
        } catch {
            DebugLog.write("ИИ: \(purpose) — модель не ответила: \(error.localizedDescription)")
            return .failure(Failure(code: "failed", message: String(localized: "Модель не ответила: \(error.localizedDescription)")))
        }
    }
}

/// Пересказ письма в правой панели.
enum SummaryState: Equatable {
    case loading
    case ready(String)
    case failed(code: String, message: String)
}

/// Разметка «Не разобрано» моделью.
enum LabelingState: Equatable {
    case idle
    case running(done: Int, total: Int)
    case finished(count: Int)
    case failed(String)
}
