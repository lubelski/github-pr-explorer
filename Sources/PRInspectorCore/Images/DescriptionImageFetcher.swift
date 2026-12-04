import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Downloads one image. The real one is an ephemeral URLSession that never sends a token and
/// follows redirects only to allowed hosts. Tests answer from memory.
public protocol DescriptionImageTransport: Sendable {
    /// The file at `url`, or an error. Gives up once more than `maxBytes` have come.
    func download(_ url: URL, maxBytes: Int) async throws(DescriptionImageDownloadError) -> Data
}

public enum DescriptionImageDownloadError: Error, Sendable, Hashable {
    /// GitHub answered with this status. 403 and 404 usually mean a signed address expired.
    case status(Int)
    case tooLarge
    case hostNotAllowed(String)
    case failed(String)
}

/// The hosts an image is fetched from: those GitHub's rendered HTML names for images, and the
/// storage GitHub sends them on to. Any other host, from the start or after a redirect, is
/// refused, so nothing is fetched from a third party's server and this Mac's address is not
/// handed to one. Third-party images come through GitHub's proxy, `camo`.
public enum DescriptionImageHosts {
    static let exact: Set<String> = [
        "private-user-images.githubusercontent.com",
        "user-images.githubusercontent.com",
        "camo.githubusercontent.com",
        "objects.githubusercontent.com",
    ]

    public static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased() else { return false }
        if exact.contains(host) { return true }
        // GitHub's upload buckets, such as github-production-user-asset-6210df.s3.amazonaws.com.
        return host.hasPrefix("github-production-user-asset-") && host.hasSuffix(".s3.amazonaws.com")
    }
}

/// What came of asking for one image.
public enum DescriptionImageResult: Sendable, Hashable {
    case stored(file: URL, pixelWidth: Int, pixelHeight: Int)
    case failed(String)
}

/// What came of asking for one image, with each step taken on the way, in words a person can
/// read and pass on. A step names hosts and statuses, never a signed address or a token.
public struct DescriptionImageReport: Sendable, Hashable {
    public var result: DescriptionImageResult
    public var steps: [String]
}

/// Fetches description images when a description is shown, never during a sync run.
///
/// For the images a pull request's description wants that are not stored, it asks GitHub for
/// the description rendered as HTML (`bodyHTML`), which names each image by an address it can
/// be fetched from without a token: a signed address good for about five minutes for an
/// upload, or GitHub's proxy for any other image. It matches those to the images by GitHub's
/// asset ID or by the original address, downloads them at once, checks each one, and stores
/// it. A signed address that answers 403 or 404 has usually expired, sometimes because GitHub
/// served a rendering it had kept, so the HTML is asked for once more.
///
/// The HTML query goes through `GitHubSync`, so it counts against the same budget and is sent
/// one at a time with the sync's own requests. Downloads go to image hosts, not the API, three
/// at a time.
public actor DescriptionImageFetcher {
    /// The largest file kept.
    public static let maxBytes = 25 * 1024 * 1024
    /// The most pixels an image may have, to keep a hostile file from taking the memory.
    public static let maxPixels = 50_000_000
    static let concurrentDownloads = 3
    /// The kinds of file drawn. Not SVG, which can carry scripts and is not drawn as an image.
    static let allowedTypes: [String: String] = [
        UTType.png.identifier: "png", UTType.jpeg.identifier: "jpg", UTType.gif.identifier: "gif",
        UTType.webP.identifier: "webp", UTType.heic.identifier: "heic",
    ]

    private let store: DescriptionImageStore
    private let transport: any DescriptionImageTransport
    private let bodyHTML: @Sendable (String) async throws -> String
    private let now: @Sendable () -> Date
    /// Images being fetched now, by key, so two asks for one image make one fetch.
    private var inFlight: [String: Task<DescriptionImageResult, Never>] = [:]
    /// The steps taken for each image in its last fetch, by key.
    private var steps: [String: [String]] = [:]

    private func note(_ key: String, _ step: String) {
        steps[key, default: []].append(step)
    }

    public init(store: DescriptionImageStore = DescriptionImageStore(),
                transport: any DescriptionImageTransport = URLSessionDescriptionImageTransport(),
                bodyHTML: @escaping @Sendable (String) async throws -> String,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.transport = transport
        self.bodyHTML = bodyHTML
        self.now = now
    }

    /// What is known about each image without fetching: stored ones with their file, failed ones
    /// not yet due to be tried again. Images missing from the answer are to be fetched.
    public func known(_ images: [MarkdownImage]) -> [String: DescriptionImageResult] {
        var known: [String: DescriptionImageResult] = [:]
        for image in images {
            switch store.record(for: image.key)?.state {
            case .stored(let name, let width, let height, let bytes)?:
                known[image.key] = .stored(file: store.fileURL(name), pixelWidth: width, pixelHeight: height)
                steps[image.key] = ["Found on disk: \(width) × \(height) pixels, \(bytes.formatted(.byteCount(style: .file)))."]
            case .failed(let reason, let attempts, let retryAt)? where retryAt > now():
                known[image.key] = .failed(reason)
                steps[image.key] = ["Failed before (\(attempts == 1 ? "once" : "\(attempts) times")): \(reason) It is tried again after \(retryAt.formatted(date: .omitted, time: .standard))."]
            default:
                break
            }
        }
        store.touch(images.map(\.key), at: now())
        return known
    }

    /// Fetches the images of one pull request's description, and says what came of each.
    public func fetch(_ images: [MarkdownImage], pullRequestID: String) async -> [String: DescriptionImageResult] {
        await reports(images, pullRequestID: pullRequestID).mapValues(\.result)
    }

    /// `fetch`, with the steps taken for each image.
    public func reports(_ images: [MarkdownImage], pullRequestID: String) async -> [String: DescriptionImageReport] {
        let results = await fetchResults(images, pullRequestID: pullRequestID)
        var reports: [String: DescriptionImageReport] = [:]
        for (key, result) in results { reports[key] = DescriptionImageReport(result: result, steps: steps[key] ?? []) }
        return reports
    }

    private func fetchResults(_ images: [MarkdownImage], pullRequestID: String) async -> [String: DescriptionImageResult] {
        var results = known(images)
        var missing: [MarkdownImage] = []
        var waiting: [String: Task<DescriptionImageResult, Never>] = [:]
        for image in images where results[image.key] == nil {
            if let task = inFlight[image.key] { waiting[image.key] = task } else if !missing.contains(where: { $0.key == image.key }) { missing.append(image) }
        }
        if !missing.isEmpty {
            for image in missing { steps[image.key] = [] }
            let batch = Task { await self.fetchMissing(missing, pullRequestID: pullRequestID) }
            for image in missing {
                let task = Task { await batch.value[image.key] ?? .failed("It was not fetched.") }
                inFlight[image.key] = task
                waiting[image.key] = task
            }
        }
        for (key, task) in waiting {
            results[key] = await task.value
            inFlight[key] = nil
        }
        return results
    }

    /// Deletes stored images no description in the index names.
    public func prune(keeping keys: Set<String>) {
        store.prune(keeping: keys)
    }

    private func fetchMissing(_ images: [MarkdownImage], pullRequestID: String) async -> [String: DescriptionImageResult] {
        var results: [String: DescriptionImageResult] = [:]
        var remaining = images
        for attempt in 0..<2 where !remaining.isEmpty {
            for image in remaining { note(image.key, "Asked GitHub for the description as HTML (bodyHTML), try \(attempt + 1) of 2.") }
            let html: String
            do {
                html = try await bodyHTML(pullRequestID)
            } catch {
                let reason = "GitHub's rendering of the description could not be had: \(Self.describe(error))"
                for image in remaining {
                    note(image.key, "That request failed: \(Self.describe(error))")
                    results[image.key] = failure(image, reason)
                }
                return results
            }
            let addresses = Self.addresses(in: html)
            let hosts = addresses.hosts.isEmpty ? "none" : addresses.hosts.joined(separator: ", ")
            for image in remaining {
                note(image.key, "The HTML has \(addresses.imageCount) image\(addresses.imageCount == 1 ? "" : "s"), on \(hosts).")
                if let url = addresses.url(for: image) {
                    let how = image.assetID.map { addresses.byAssetID[$0] == url ? "by its asset ID" : "by its address" } ?? "by its address"
                    note(image.key, "Matched \(how) to an address on \(url.host() ?? "an unknown host").")
                } else {
                    note(image.key, image.assetID == nil
                         ? "No image in the HTML has this address as its original (data-canonical-src)."
                         : "No image in the HTML has this asset ID.")
                }
            }
            var expired: [MarkdownImage] = []
            let downloads = await download(remaining, from: addresses)
            for image in remaining {
                switch downloads[image.key] {
                case .success(let result)?:
                    results[image.key] = result
                case .failure(.status(let status))? where (status == 403 || status == 404) && attempt == 0:
                    note(image.key, "The download answered \(status), which usually means the signed address had expired. Asking for the HTML again.")
                    expired.append(image)
                case .failure(let error)?:
                    note(image.key, "The download failed: \(Self.describe(error))")
                    results[image.key] = failure(image, Self.describe(error))
                case nil where addresses.url(for: image) != nil:
                    note(image.key, "No download was made for it.")
                    results[image.key] = failure(image, "It was found in GitHub's rendering but not downloaded.")
                case nil:
                    results[image.key] = failure(image, "GitHub's rendering of the description does not show it.")
                }
            }
            remaining = expired
        }
        return results
    }

    /// Downloads each image GitHub's HTML gives an address for, three at a time, and stores it.
    private func download(_ images: [MarkdownImage], from addresses: Addresses)
        async -> [String: Result<DescriptionImageResult, DescriptionImageDownloadError>] {
        let jobs: [(MarkdownImage, URL)] = images.compactMap { image in addresses.url(for: image).map { (image, $0) } }
        var results: [String: Result<DescriptionImageResult, DescriptionImageDownloadError>] = [:]
        let transport = transport
        // A plain iterator, not a local function that captures the group and an index: built
        // for release, that form sometimes started no downloads at all.
        var queue = jobs.makeIterator()
        await withTaskGroup(of: (MarkdownImage, Result<Data, DescriptionImageDownloadError>).self) { group in
            for _ in 0..<Self.concurrentDownloads {
                guard let job = queue.next() else { break }
                group.addTask { (job.0, await Self.download(job.1, with: transport)) }
            }
            while let (image, outcome) = await group.next() {
                switch outcome {
                case .success(let data): results[image.key] = .success(keep(data, for: image))
                case .failure(let error): results[image.key] = .failure(error)
                }
                if let job = queue.next() {
                    group.addTask { (job.0, await Self.download(job.1, with: transport)) }
                }
            }
        }
        return results
    }

    private static func download(_ url: URL, with transport: any DescriptionImageTransport)
        async -> Result<Data, DescriptionImageDownloadError> {
        guard DescriptionImageHosts.allows(url) else { return .failure(.hostNotAllowed(url.host() ?? "?")) }
        do throws(DescriptionImageDownloadError) {
            return .success(try await transport.download(url, maxBytes: maxBytes))
        } catch {
            return .failure(error)
        }
    }

    /// Checks a downloaded file and stores it, or notes why not.
    private func keep(_ data: Data, for image: MarkdownImage) -> DescriptionImageResult {
        note(image.key, "Downloaded \(data.count.formatted(.byteCount(style: .file))).")
        switch Self.check(data) {
        case .failure(let reason):
            note(image.key, "Refused by the check: \(reason.message)")
            return failure(image, reason.message)
        case .success(let checked):
            note(image.key, "Checked: \(checked.fileExtension.uppercased()), \(checked.pixelWidth) × \(checked.pixelHeight) pixels. Stored.")
            do {
                let record = try store.store(data, for: image.key, fileExtension: checked.fileExtension,
                                             pixelWidth: checked.pixelWidth, pixelHeight: checked.pixelHeight, at: now())
                guard case .stored(let name, let width, let height, _) = record.state else { return .failed("It could not be kept.") }
                return .stored(file: store.fileURL(name), pixelWidth: width, pixelHeight: height)
            } catch {
                return failure(image, "It could not be written to disk.")
            }
        }
    }

    private func failure(_ image: MarkdownImage, _ reason: String) -> DescriptionImageResult {
        store.fail(image.key, reason: reason, at: now())
        return .failed(reason)
    }

    // MARK: Checking a file

    struct Checked: Equatable {
        var fileExtension: String
        var pixelWidth: Int
        var pixelHeight: Int
    }

    struct CheckFailure: Error, Equatable { var message: String }

    /// Whether a file is an image of an allowed kind and size, read by ImageIO from its bytes,
    /// whatever its address or the server said it was.
    static func check(_ data: Data) -> Result<Checked, CheckFailure> {
        guard data.count <= maxBytes else { return .failure(CheckFailure(message: "It is larger than 25 MB.")) }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?
        else { return .failure(CheckFailure(message: "It is not an image.")) }
        guard let fileExtension = allowedTypes[type] else {
            return .failure(CheckFailure(message: "It is a kind of file that is not drawn (\(type))."))
        }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return .failure(CheckFailure(message: "Its size could not be read.")) }
        guard width * height <= maxPixels else { return .failure(CheckFailure(message: "It has more than 50 million pixels.")) }
        return .success(Checked(fileExtension: fileExtension, pixelWidth: width, pixelHeight: height))
    }

    // MARK: Reading GitHub's HTML

    /// The addresses GitHub's HTML gives each image: by asset ID for uploads, and by the
    /// original address (`data-canonical-src`) for images it proxies.
    struct Addresses: Equatable {
        var byAssetID: [String: URL] = [:]
        var byOriginal: [String: URL] = [:]
        /// How many `<img>` tags the HTML has, and the hosts they point to, for the steps.
        var imageCount = 0
        var hosts: [String] = []

        func url(for image: MarkdownImage) -> URL? {
            if let id = image.assetID, let url = byAssetID[id] { return url }
            return byOriginal[image.url]
        }
    }

    static func addresses(in html: String) -> Addresses {
        var addresses = Addresses()
        var rest = Substring(html)
        while let open = rest.range(of: "<img", options: .caseInsensitive) {
            guard let close = rest[open.upperBound...].firstIndex(of: ">") else { break }
            let tag = rest[open.lowerBound...close]
            rest = rest[rest.index(after: close)...]
            guard let image = MarkdownImage.htmlImage(tag), let url = URL(string: image.url) else { continue }
            addresses.imageCount += 1
            if let host = url.host(), !addresses.hosts.contains(host) { addresses.hosts.append(host) }
            if let id = image.assetID { addresses.byAssetID[id] = url }
            if let original = MarkdownImage.attribute("data-canonical-src", of: tag) {
                addresses.byOriginal[original] = url
                if let id = MarkdownImage.assetID(in: original) { addresses.byAssetID[id] = addresses.byAssetID[id] ?? url }
            }
        }
        return addresses
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case let error as DescriptionImageDownloadError:
            switch error {
            case .status(let status): "GitHub answered \(status)."
            case .tooLarge: "It is larger than 25 MB."
            case .hostNotAllowed(let host): "It is on \(host), which images are not fetched from."
            case .failed(let message): message
            }
        case let error as GitHubRequestError:
            error.problem.explanation
        default:
            "\(type(of: error))"
        }
    }
}

/// URLSession with an ephemeral configuration: no cookies, no cache, no credentials, so nothing
/// it fetches is kept anywhere but the image store, and no token goes with it. Redirects are
/// followed only to `DescriptionImageHosts`.
public final class URLSessionDescriptionImageTransport: DescriptionImageTransport, @unchecked Sendable {
    private let session: URLSession

    /// `protocolClasses` is for tests, which answer from a stub `URLProtocol`.
    public init(timeout: TimeInterval = 30, protocolClasses: [AnyClass]? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = timeout
        configuration.waitsForConnectivity = false
        configuration.httpMaximumConnectionsPerHost = DescriptionImageFetcher.concurrentDownloads
        session = URLSession(configuration: configuration)
    }

    public func download(_ url: URL, maxBytes: Int) async throws(DescriptionImageDownloadError) -> Data {
        guard DescriptionImageHosts.allows(url) else { throw .hostNotAllowed(url.host() ?? "?") }
        var request = URLRequest(url: url)
        request.setValue(GitHubAPIClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("image/png, image/jpeg, image/gif, image/webp, image/heic", forHTTPHeaderField: "Accept")
        let redirects = RedirectGuard()
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: redirects)
            guard let http = response as? HTTPURLResponse else { throw DescriptionImageDownloadError.failed("No HTTP answer.") }
            // A redirect this session refused to follow comes back as the redirect itself.
            if (300..<400).contains(http.statusCode) { throw DescriptionImageDownloadError.hostNotAllowed("a redirect to another host") }
            guard http.statusCode == 200 else { throw DescriptionImageDownloadError.status(http.statusCode) }
            if http.expectedContentLength > Int64(maxBytes) { throw DescriptionImageDownloadError.tooLarge }
            var data = Data()
            if http.expectedContentLength > 0 { data.reserveCapacity(Int(http.expectedContentLength)) }
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes { throw DescriptionImageDownloadError.tooLarge }
            }
            return data
        } catch let error as DescriptionImageDownloadError {
            throw error
        } catch {
            if redirects.refused { throw .hostNotAllowed("a redirect to another host") }
            throw .failed("The download failed (\(type(of: error))).")
        }
    }

}

/// Follows a redirect only to an allowed host, and drops any Authorization header, though none
/// is ever set. Notes a refusal, so the download can say why it failed.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _refused = false
    var refused: Bool { lock.withLock { _refused } }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, DescriptionImageHosts.allows(url) else {
            lock.withLock { _refused = true }
            return nil
        }
        var next = request
        next.setValue(nil, forHTTPHeaderField: "Authorization")
        return next
    }
}
