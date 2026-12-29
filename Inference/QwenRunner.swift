import Foundation

/// Служба вызывает движок на одной очереди. Между письмами оставляем
/// только веса, у каждого запроса свой контекст и свой ограничитель вывода.
final class QwenRunner {
    private let model: OpaquePointer
    private let profile: ModelProfile
    private static let batchSize = 256

    private static let metal: ggml_backend_dev_t? = {
        // Диагностика библиотеки может содержать метаданные файла и куски запроса.
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
        return ggml_backend_dev_by_name("MTL0")
    }()

    static func inspect(file: FileHandle) throws -> (name: String, architecture: String, context: Int) {
        let model = try load(file: file, inspecting: true)
        defer { llama_model_free(model) }
        let profile = try ModelProfile(model: model)
        // Проверяем также построение графа в поставляемой версии llama.cpp.
        // В режиме no_alloc библиотека не читает веса и не запускает вычисления.
        guard let context = makeContext(model: model, window: profile.context) else {
            throw InferenceFailure.invalid
        }
        llama_free(context)
        return (profile.name, profile.architecture, profile.context)
    }

    init(file: FileHandle) throws {
        let loaded = try Self.load(file: file, inspecting: false)
        do {
            profile = try ModelProfile(model: loaded)
            model = loaded
        } catch {
            llama_model_free(loaded)
            throw error
        }
    }

    private static func load(file: FileHandle, inspecting: Bool) throws -> OpaquePointer {
        let metal = Self.metal
        guard inspecting || metal != nil else { throw InferenceFailure.unavailable }
        // Используем только переданный дескриптор. Повторное открытие
        // по имени позволило бы подменить файл после проверки.
        let fd = dup(file.fileDescriptor)
        guard fd >= 0 else { throw InferenceFailure.load }
        guard let stream = fdopen(fd, "rb") else {
            close(fd)
            throw InferenceFailure.load
        }
        // llama.cpp заимствует FILE* на время загрузки. Отображение mmap
        // остаётся у модели и после закрытия дубликата.
        defer { fclose(stream) }
        var attributes = stat()
        guard fstat(fd, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
              fcntl(fd, F_GETFL) & O_ACCMODE == O_RDONLY,
              fseeko(stream, 0, SEEK_SET) == 0 else { throw InferenceFailure.load }

        // Отсекаем чужие форматы и неправдоподобные размеры таблиц, прежде
        // чем библиотека выделит память под их разбор. GGUF v3, little endian.
        var header = [UInt64](repeating: 0, count: 3)
        let count = pread(fd, &header, 24, 0)
        guard count >= 0 else { throw InferenceFailure.load }
        guard count == 24, header[0] == 0x00000003_46554747,
              (1...100_000).contains(header[1]), (1...4096).contains(header[2]) else {
            throw InferenceFailure.invalid
        }
        var devices: [ggml_backend_dev_t?] = [metal, nil]
        let loaded = devices.withUnsafeMutableBufferPointer { devices in
            var params = llama_model_default_params()
            params.devices = devices.baseAddress
            // Без Metal допустима только проверка, без выделения памяти
            // под веса. При ошибке загрузки на CPU не переключаемся.
            params.n_gpu_layers = metal == nil ? 0 : -1
            params.no_alloc = inspecting
            params.use_mmap = !inspecting
            return llama_model_load_from_file_ptr(stream, params)
        }
        guard let loaded else { throw inspecting ? InferenceFailure.invalid : .load }
        return loaded
    }

    deinit { llama_model_free(model) }

    private static func makeContext(model: OpaquePointer, window: Int) -> OpaquePointer? {
        var params = llama_context_default_params()
        params.n_ctx = UInt32(window)
        params.n_batch = UInt32(batchSize)
        params.n_ubatch = params.n_batch
        params.n_threads = 4
        params.n_threads_batch = 4
        return llama_init_from_model(model, params)
    }

    func generate(_ request: InferenceRequest, cancelled: () -> Bool, emit: (String) -> Void) throws {
        guard (1...2048).contains(request.maxTokens), !request.messages.isEmpty,
              let vocab = llama_model_get_vocab(model) else { throw InferenceFailure.invalid }
        var tokens = try profile.prompt(request, vocab: vocab, cancelled: cancelled)
        let needed = tokens.count + request.maxTokens
        guard let window = ModelProfile.windows.first(where: { $0 >= needed }),
              window <= profile.context else { throw InferenceFailure.context }
        if cancelled() { throw InferenceFailure.cancelled }

        guard let context = Self.makeContext(model: model, window: window) else { throw InferenceFailure.load }
        defer {
            llama_synchronize(context)
            llama_memory_clear(llama_get_memory(context), true)
            llama_free(context)
        }
        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else {
            throw InferenceFailure.generation
        }
        defer { llama_sampler_free(sampler) }
        if let grammar = request.grammar {
            guard !grammar.isEmpty, !grammar.utf8.contains(0),
                  let rule = llama_sampler_init_grammar(vocab, grammar, "root") else {
                throw InferenceFailure.invalid
            }
            llama_sampler_chain_add(sampler, rule)
        }
        let temperature = request.temperature ?? 0.7
        guard (0...2).contains(temperature) else { throw InferenceFailure.invalid }
        if temperature == 0 {
            llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        } else {
            llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20))
            llama_sampler_chain_add(sampler, llama_sampler_init_top_p(temperature <= 0.1 ? 0.95 : 0.8, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_temp(Float(temperature)))
            llama_sampler_chain_add(sampler, llama_sampler_init_dist(temperature <= 0.1 ? 1 : UInt32.max))
        }

        // У Metal нет прерывания посередине llama_decode. Длинное письмо
        // читаем порциями, чтобы «Стоп» работал и до первого токена ответа.
        try tokens.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { throw InferenceFailure.invalid }
            for offset in stride(from: 0, to: buffer.count, by: Self.batchSize) {
                if cancelled() { throw InferenceFailure.cancelled }
                let count = min(Self.batchSize, buffer.count - offset)
                guard llama_decode(context, llama_batch_get_one(base + offset, Int32(count))) == 0 else {
                    throw InferenceFailure.generation
                }
            }
        }
        var bytes = [UInt8]()
        var piece = [CChar](repeating: 0, count: 1024)
        for generated in 0...request.maxTokens {
            if cancelled() { throw InferenceFailure.cancelled }
            var token = llama_sampler_sample(sampler, context, -1)
            if cancelled() { throw InferenceFailure.cancelled }
            guard token >= 0 else { throw InferenceFailure.generation }
            if llama_vocab_is_eog(vocab, token) {
                guard bytes.isEmpty else { throw InferenceFailure.generation }
                return
            }
            // Оборванный ответ не должен попасть в редактор даже при валидном JSON.
            guard generated < request.maxTokens else { throw InferenceFailure.truncated }
            let size = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, false)
            guard size > 0 else { throw InferenceFailure.generation }
            // Русская буква или иероглиф могут прийти в нескольких токенах.
            bytes.append(contentsOf: piece.prefix(Int(size)).map { UInt8(bitPattern: $0) })
            if let text = String(validating: bytes, as: UTF8.self) {
                emit(text)
                bytes.removeAll(keepingCapacity: true)
            } else if bytes.count > piece.count {
                throw InferenceFailure.generation
            }
            if cancelled() { throw InferenceFailure.cancelled }
            let result = withUnsafeMutablePointer(to: &token) {
                llama_decode(context, llama_batch_get_one($0, 1))
            }
            guard result == 0 else { throw InferenceFailure.generation }
        }
    }
}
