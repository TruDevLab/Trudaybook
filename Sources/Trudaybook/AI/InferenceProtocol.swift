import Foundation
import Security
import CryptoKit

// Этот файл компилируется в обе цели. Никаких путей из запроса служба
// не открывает: приложение передаёт ей уже проверенный дескриптор.
struct InferenceMessage: Codable {
    let role: String
    let text: String
}

struct InferenceRequest: Codable {
    let messages: [InferenceMessage]
    let temperature: Double?
    let grammar: String?
    let maxTokens: Int
}

enum InferenceFailure: String, Error {
    case invalid, load, context, cancelled, truncated, generation, unavailable
}

@objc protocol InferenceServiceProtocol {
    func inspect(_ id: String, model: FileHandle, reply: @escaping (String, String) -> Void)
    func prepare(_ id: String, model: FileHandle, reply: @escaping (String, String) -> Void)
    func run(_ id: String, request: Data, model: FileHandle?, reply: @escaping (String, String) -> Void)
    func cancel(_ id: String)
}

@objc protocol InferenceProgressProtocol {
    func append(_ text: String, to id: String)
}

enum InferenceIdentity {
    static let service = "com.trudaybook.Trudaybook.Inference"

    // Сертификат у каждой локальной сборки свой. Одна лишь проверка bundle id
    // позволила бы подставить одноимённый процесс с другой подписью.
    static func requirement(for identifiers: [String]) -> String? {
        var running: SecCode?
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
              SecCodeCopyStaticCode(running, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certs = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certs.first else { return nil }
        // Язык требований codesign задаёт отпечаток сертификата именно в этом формате.
        let digest = Insecure.SHA1.hash(data: SecCertificateCopyData(leaf) as Data)
            .map { String(format: "%02x", $0) }.joined()
        let names = identifiers.map { "identifier \"\($0)\"" }.joined(separator: " or ")
        return "(\(names)) and certificate leaf = H\"\(digest)\""
    }
}
