import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PRInspectorCore

/// Description images, fetched when a description is shown: matched in GitHub's rendered HTML,
/// downloaded without a token, checked and stored. Nothing here touches the network or the real
/// Application Support folder.
@Suite struct DescriptionImageFetcherTests {
    static let assetA = "00000000-0000-4000-8000-00000000000a"
    static let assetB = "00000000-0000-4000-8000-00000000000b"
    static let uploadA = MarkdownImage(alt: "Before", url: "https://github.com/user-attachments/assets/\(assetA)")
    static let uploadB = MarkdownImage(alt: "After", url: "https://github.com/user-attachments/assets/\(assetB)", width: 600)
    static let badge = MarkdownImage(alt: "Build", url: "https://badges.acme.example/build.svg")
    static func signed(_ asset: String, _ jwt: String = "one") -> String {
        "https://private-user-images.githubusercontent.com/1/700-\(asset).png?jwt=\(jwt)"
    }

    let folder = FileManager.default.temporaryDirectory.appending(path: "description-images-\(UUID().uuidString)")
    let clock = TestClock()

    func fetcher(_ transport: FakeImageTransport, html: HTMLSource, byteLimit: Int = DescriptionImageStore.standardByteLimit) -> DescriptionImageFetcher {
        let clock = clock
        return DescriptionImageFetcher(store: DescriptionImageStore(folder: folder, byteLimit: byteLimit), transport: transport,
                                       bodyHTML: { _ in try html.next() }, now: { clock.now })
    }

    @Test func anUploadIsMatchedByItsAssetIDStoredAndThenReadFromDisk() async throws {
        let transport = FakeImageTransport()
        transport.files[Self.signed(Self.assetA)] = png(width: 40, height: 30)
        let html = HTMLSource([#"<p><a href="x"><img src="\#(Self.signed(Self.assetA))" alt="Before"></a></p>"#])
        let fetcher = fetcher(transport, html: html)

        let first = await fetcher.fetch([Self.uploadA], pullRequestID: "PR_1")
        guard case .stored(let file, 40, 30)? = first[Self.assetA] else { Issue.record("not stored: \(first)"); return }
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(file.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL)
        #expect(!file.lastPathComponent.contains(Self.assetA))
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)

        // Asked again, it comes from disk: no HTML, no download.
        let again = await fetcher.fetch([Self.uploadA], pullRequestID: "PR_1")
        #expect(again == first)
        #expect(html.calls == 1)
        #expect(transport.requested.count == 1)
        // The signed address is never written down.
        let records = try String(contentsOf: folder.appending(path: DescriptionImageStore.recordsName), encoding: .utf8)
        #expect(!records.contains("jwt"))
    }

    @Test func anImageElsewhereIsFetchedThroughGitHubsProxyNeverFromItsOwnHost() async {
        let transport = FakeImageTransport()
        let camo = "https://camo.githubusercontent.com/abc/def"
        transport.files[camo] = png(width: 10, height: 10)
        let html = HTMLSource([#"<img src="\#(camo)" data-canonical-src="\#(Self.badge.url)" alt="Build">"#])
        let results = await fetcher(transport, html: html).fetch([Self.badge], pullRequestID: "PR_1")
        guard case .stored = results[Self.badge.key] else { Issue.record("not stored: \(results)"); return }
        #expect(transport.requested == [camo])
    }

    @Test func anExpiredAddressAsksForTheHTMLOnceMore() async {
        let transport = FakeImageTransport()
        transport.statuses[Self.signed(Self.assetA, "stale")] = 404
        transport.files[Self.signed(Self.assetA, "fresh")] = png(width: 20, height: 20)
        let html = HTMLSource([#"<img src="\#(Self.signed(Self.assetA, "stale"))">"#, #"<img src="\#(Self.signed(Self.assetA, "fresh"))">"#])
        let results = await fetcher(transport, html: html).fetch([Self.uploadA], pullRequestID: "PR_1")
        guard case .stored = results[Self.assetA] else { Issue.record("not stored: \(results)"); return }
        #expect(html.calls == 2)
    }

    @Test func theStepsSayWhatHappenedAndNeverHoldASignedAddress() async {
        let transport = FakeImageTransport()
        transport.statuses[Self.signed(Self.assetA, "stale")] = 404
        transport.files[Self.signed(Self.assetA, "fresh")] = png(width: 20, height: 10)
        let html = HTMLSource([#"<img src="\#(Self.signed(Self.assetA, "stale"))">"#, #"<img src="\#(Self.signed(Self.assetA, "fresh"))">"#])
        let reports = await fetcher(transport, html: html).reports([Self.uploadA, Self.badge], pullRequestID: "PR_1")
        let steps = reports[Self.assetA]?.steps ?? []
        #expect(steps.contains { $0.contains("try 1 of 2") } && steps.contains { $0.contains("try 2 of 2") })
        #expect(steps.contains { $0.contains("answered 404") })
        #expect(steps.contains { $0.contains("private-user-images.githubusercontent.com") })
        #expect(steps.last?.hasPrefix("Checked: PNG, 20 × 10 pixels") == true)
        #expect(reports[Self.badge.key]?.steps.contains("No image in the HTML has this address as its original (data-canonical-src).") == true)
        #expect(!reports.values.flatMap(\.steps).contains { $0.contains("jwt") })
    }

    @Test func aSecondExpiryFailsAndWaitsBeforeTryingAgain() async {
        let transport = FakeImageTransport()
        transport.statuses[Self.signed(Self.assetA)] = 403
        let html = HTMLSource([#"<img src="\#(Self.signed(Self.assetA))">"#])
        let fetcher = fetcher(transport, html: html)
        let first = await fetcher.fetch([Self.uploadA], pullRequestID: "PR_1")
        #expect(first[Self.assetA] == .failed("GitHub answered 403."))
        #expect(html.calls == 2)

        // Within the wait, the failure is known and nothing is asked.
        clock.advance(30)
        _ = await fetcher.fetch([Self.uploadA], pullRequestID: "PR_1")
        #expect(html.calls == 2)
        // After it, it is tried again.
        clock.advance(60)
        _ = await fetcher.fetch([Self.uploadA], pullRequestID: "PR_1")
        #expect(html.calls == 4)
    }

    @Test func filesThatAreNotAllowedImagesAreRefused() async {
        let transport = FakeImageTransport()
        let svg = Self.signed(Self.assetA)
        transport.files[svg] = Data(#"<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>"#.utf8)
        transport.files[Self.signed(Self.assetB)] = Data("not an image at all".utf8)
        let html = HTMLSource([#"<img src="\#(svg)"><img src="\#(Self.signed(Self.assetB))">"#])
        let results = await fetcher(transport, html: html).fetch([Self.uploadA, Self.uploadB], pullRequestID: "PR_1")
        guard case .failed? = results[Self.assetA], case .failed? = results[Self.assetB] else { Issue.record("\(results)"); return }
    }

    @Test func aHostOutsideGitHubIsNeverAsked() async {
        let transport = FakeImageTransport()
        let html = HTMLSource([#"<img src="https://tracker.acme.example/\#(Self.assetA).png" data-canonical-src="\#(Self.uploadA.url)">"#])
        let results = await fetcher(transport, html: html).fetch([Self.uploadA], pullRequestID: "PR_1")
        #expect(results[Self.assetA] == .failed("It is on tracker.acme.example, which images are not fetched from."))
        #expect(transport.requested.isEmpty)
        #expect(!DescriptionImageHosts.allows(URL(string: "http://private-user-images.githubusercontent.com/1/a.png")!))
        #expect(DescriptionImageHosts.allows(URL(string: "https://github-production-user-asset-6210df.s3.amazonaws.com/1/a.png")!))
        #expect(!DescriptionImageHosts.allows(URL(string: "https://evil.s3.amazonaws.com/1/a.png")!))
    }

    @Test func anImageTheHTMLLeavesOutFails() async {
        let results = await fetcher(FakeImageTransport(), html: HTMLSource(["<p>No images.</p>"]))
            .fetch([Self.uploadA], pullRequestID: "PR_1")
        #expect(results[Self.assetA] == .failed("GitHub's rendering of the description does not show it."))
    }

    @Test func twoAsksAtOnceMakeOneDownload() async {
        let transport = FakeImageTransport()
        transport.delay = .milliseconds(100)
        transport.files[Self.signed(Self.assetA)] = png(width: 8, height: 8)
        let html = HTMLSource([#"<img src="\#(Self.signed(Self.assetA))">"#])
        let fetcher = fetcher(transport, html: html)
        async let one = fetcher.fetch([Self.uploadA], pullRequestID: "PR_1")
        async let two = fetcher.fetch([Self.uploadA], pullRequestID: "PR_1")
        let (a, b) = await (one, two)
        #expect(a == b)
        #expect(transport.requested.count == 1)
        #expect(html.calls == 1)
    }

    @Test func theStoreKeepsUnderItsSizeAndDropsWhatNoDescriptionNames() async throws {
        let store = DescriptionImageStore(folder: folder, byteLimit: 250)
        let data = Data(repeating: 1, count: 100)
        try store.store(data, for: "a", fileExtension: "png", pixelWidth: 1, pixelHeight: 1, at: clock.now)
        clock.advance(1)
        try store.store(data, for: "b", fileExtension: "png", pixelWidth: 1, pixelHeight: 1, at: clock.now)
        clock.advance(1)
        store.touch(["a"], at: clock.now)
        clock.advance(1)
        try store.store(data, for: "c", fileExtension: "png", pixelWidth: 1, pixelHeight: 1, at: clock.now)
        // Over 250 bytes: b, shown longest ago, goes.
        #expect(store.record(for: "b") == nil)
        #expect(store.record(for: "a") != nil && store.record(for: "c") != nil)
        #expect(store.totalBytes == 200)

        store.prune(keeping: ["c"])
        #expect(store.record(for: "a") == nil)
        // A new store over the same folder reads what was kept.
        #expect(DescriptionImageStore(folder: folder).record(for: "c") != nil)
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
        #expect((attributes[.posixPermissions] as? Int) == 0o700)
    }

    @Test func checkingReadsTheKindFromTheBytes() throws {
        #expect(try DescriptionImageFetcher.check(png(width: 3, height: 2)).get() == .init(fileExtension: "png", pixelWidth: 3, pixelHeight: 2))
        guard case .failure = DescriptionImageFetcher.check(Data("<svg/>".utf8)) else { Issue.record("SVG allowed"); return }
    }

    // MARK: Through the sync

    @Test func bodyHTMLIsOneQueryInTheSyncsBudgetAndARunNeverAsksForIt() async throws {
        let github = FakeGitHub()
        let clock = clock
        let sync = GitHubSync(transport: github, tokenProvider: FixedTokenProvider(.success(FakeGitHub.token)),
                              storage: InMemoryIndexStorage(), now: { clock.now })
        await sync.run(.full)
        #expect(github.count(.bodyHTML) == 0)

        let html = try await sync.bodyHTML(of: "PR_kwDOAPI101")
        #expect(html == "<p>No images.</p>")
        #expect(github.count(.bodyHTML) == 1)
        let sent = try #require(github.sent.last)
        #expect(sent.body.contains("PR_kwDOAPI101"))
    }

    @Test func theDownloadSendsNoTokenAndFollowsNoRedirectAwayFromGitHub() async throws {
        let transport = URLSessionDescriptionImageTransport(protocolClasses: [StubImageProtocol.self])
        let image = png(width: 5, height: 5)
        StubImageProtocol.answers = [
            "https://private-user-images.githubusercontent.com/1/ok.png": .file(image),
            "https://private-user-images.githubusercontent.com/1/moved.png": .redirect("https://github-production-user-asset-6210df.s3.amazonaws.com/1/ok.png"),
            "https://github-production-user-asset-6210df.s3.amazonaws.com/1/ok.png": .file(image),
            "https://private-user-images.githubusercontent.com/1/away.png": .redirect("https://tracker.acme.example/pixel.png"),
            "https://private-user-images.githubusercontent.com/1/big.png": .file(Data(count: 2000)),
        ]
        let ok = try await transport.download(URL(string: "https://private-user-images.githubusercontent.com/1/ok.png")!, maxBytes: 10_000)
        #expect(ok == image)
        let moved = try await transport.download(URL(string: "https://private-user-images.githubusercontent.com/1/moved.png")!, maxBytes: 10_000)
        #expect(moved == image)
        await #expect(throws: DescriptionImageDownloadError.hostNotAllowed("a redirect to another host")) {
            try await transport.download(URL(string: "https://private-user-images.githubusercontent.com/1/away.png")!, maxBytes: 10_000)
        }
        await #expect(throws: DescriptionImageDownloadError.tooLarge) {
            try await transport.download(URL(string: "https://private-user-images.githubusercontent.com/1/big.png")!, maxBytes: 1000)
        }
        #expect(!StubImageProtocol.seen.contains("https://tracker.acme.example/pixel.png"))
        #expect(StubImageProtocol.authorizations.isEmpty)
    }
}

/// More images than run at once, finishing out of order. Built for release, the first version
/// of the download loop sometimes started none of them; run this suite with
/// `swift test -c release -Xswiftc -enable-testing` to check that build.
@Suite struct DescriptionImageDownloadQueueTests {
    struct UnevenTransport: DescriptionImageTransport {
        func download(_ url: URL, maxBytes: Int) async throws(DescriptionImageDownloadError) -> Data {
            try? await Task.sleep(for: .milliseconds(Int.random(in: 5...60)))
            return png(width: 4, height: 4)
        }
    }

    @Test(arguments: 1...10) func everyMatchedImageIsDownloaded(_ run: Int) async {
        let ids = (1...5).map { "00000000-0000-4000-8000-00000000000\($0)" }
        let images = ids.map { MarkdownImage(alt: "Shot", url: "https://github.com/user-attachments/assets/\($0)") }
        let html = ids.map { #"<p><a href="x"><img src="\#(DescriptionImageFetcherTests.signed($0))"></a></p>"# }.joined()
        let folder = FileManager.default.temporaryDirectory.appending(path: "description-images-\(UUID().uuidString)")
        let fetcher = DescriptionImageFetcher(store: DescriptionImageStore(folder: folder), transport: UnevenTransport(),
                                              bodyHTML: { _ in html })
        let results = await fetcher.fetch(images, pullRequestID: "PR_1")
        for id in ids {
            guard case .stored? = results[id] else { Issue.record("run \(run), \(id): \(String(describing: results[id]))"); continue }
        }
    }
}

// MARK: Helpers

func png(width: Int, height: Int) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

/// GitHub's rendered HTML, one answer per ask; the last repeats.
final class HTMLSource: @unchecked Sendable {
    private let lock = NSLock()
    private let answers: [String]
    private var count = 0
    init(_ answers: [String]) { self.answers = answers }
    var calls: Int { lock.withLock { count } }
    func next() throws -> String {
        lock.withLock {
            defer { count += 1 }
            return answers[min(count, answers.count - 1)]
        }
    }
}

/// Image downloads answered from memory, with the addresses asked for.
final class FakeImageTransport: DescriptionImageTransport, @unchecked Sendable {
    private let lock = NSLock()
    var files: [String: Data] = [:]
    var statuses: [String: Int] = [:]
    var delay: Duration?
    private var _requested: [String] = []
    var requested: [String] { lock.withLock { _requested } }

    func download(_ url: URL, maxBytes: Int) async throws(DescriptionImageDownloadError) -> Data {
        lock.withLock { _requested.append(url.absoluteString) }
        if let delay { try? await Task.sleep(for: delay) }
        if let status = statuses[url.absoluteString] { throw .status(status) }
        guard let data = files[url.absoluteString] else { throw .status(404) }
        guard data.count <= maxBytes else { throw .tooLarge }
        return data
    }
}

/// Answers URLSession's requests from a table, recording each address and any Authorization.
final class StubImageProtocol: URLProtocol, @unchecked Sendable {
    enum Answer { case file(Data), redirect(String) }
    nonisolated(unsafe) static var answers: [String: Answer] = [:]
    nonisolated(unsafe) static var seen: [String] = []
    nonisolated(unsafe) static var authorizations: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let address = request.url!.absoluteString
        Self.seen.append(address)
        if let auth = request.value(forHTTPHeaderField: "Authorization") { Self.authorizations.append(auth) }
        switch Self.answers[address] {
        case .file(let data)?:
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "image/png"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .redirect(let target)?:
            let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": target])!
            var next = URLRequest(url: URL(string: target)!)
            next.setValue("bearer leaked", forHTTPHeaderField: "Authorization")
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            client?.urlProtocolDidFinishLoading(self)
        case nil:
            let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
