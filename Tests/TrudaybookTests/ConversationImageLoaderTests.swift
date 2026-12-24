import Foundation
import ImageIO
import Testing
@testable import TrudaybookMail

@Suite("Картинки в переписке")
struct ConversationImageLoaderTests {
    @Test func downsampleOnlyLargeImages() throws {
        let small = try #require(ConversationImageLoader.thumbnail(data: ImageResponse.picture))
        #expect(small.width == 12 && small.height == 6)
        let large = try #require(ConversationImageLoader.thumbnail(data: png(width: 2400, height: 800)))
        #expect(large.width == 1200 && large.height == 400)
        #expect(ConversationImageLoader.thumbnail(data: png(width: 40_000, height: 1)) == nil)
    }

    @Test func onlyRasterData() {
        #expect(ConversationImageLoader.thumbnail(data: Data()) == nil)
        #expect(ConversationImageLoader.thumbnail(data: Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8)) == nil)
        #expect(ConversationImageLoader.thumbnail(data: Data("%PDF-1.6".utf8)) == nil)
    }

    @Test(arguments: ["banner.jpg", "redirect-local"])
    func remotePicture(_ path: String) async {
        let image = await load("https://images.example.test/\(path)")
        #expect(image?.width == 12)
        #expect(image?.height == 6)
    }

    @Test(arguments: [
        "http://images.example.test/banner.jpg",
        "https://name:password@images.example.test/banner.jpg",
        "https://%FF@images.example.test/banner.jpg",
        "https://images.example.test/redirect-http",
        "https://images.example.test/redirect-host",
        "https://images.example.test/missing",
        "https://images.example.test/not-an-image",
        "https://images.example.test/large-header",
        "https://images.example.test/large-body"
    ])
    func rejected(_ address: String) async {
        let image = await load(address)
        #expect(image == nil)
    }

    private func load(_ address: String) async -> CGImage? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageResponse.self]
        return await ConversationImageLoader.thumbnail(url: URL(string: address)!, configuration: configuration)
    }
}

private func png(width: Int, height: Int) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let data = NSMutableData()
    let writer = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, context.makeImage()!, nil)
    CGImageDestinationFinalize(writer)
    return data as Data
}

/// Сервер может прислать ошибку с картинкой, чужой формат с типом image/png
/// или уже после корректной картинки продолжать передачу без Content-Length.
private final class ImageResponse: URLProtocol {
    static let picture = png(width: 12, height: 6)
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let redirects = [
            "/redirect-local": "https://images.example.test/banner.jpg",
            "/redirect-http": "http://images.example.test/banner.jpg",
            "/redirect-host": "https://other.example.test/banner.jpg"
        ]
        if let location = redirects[url.path] {
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": location])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: location)!), redirectResponse: response)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        var headers = ["Content-Type": "image/png"]
        if url.path == "/large-header" { headers["Content-Length"] = "10485761" }
        let response = HTTPURLResponse(url: url, statusCode: url.path == "/missing" ? 404 : 200,
                                       httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: url.path == "/not-an-image" ? Data("<html/>".utf8) : Self.picture)
        if url.path == "/large-body" {
            client?.urlProtocol(self, didLoad: Data(repeating: 0, count: 10 * 1024 * 1024))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}
