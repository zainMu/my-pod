import Foundation

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }

    static func text(for error: Error) -> String {
        if let failure = error as? Failure { return failure.message }
        if error is URLError { return "تعذّر الاتصال. تحقّق من الإنترنت ثم حاول مجددًا." }
        return error.localizedDescription
    }
}

enum Web {
    static let session: URLSession = {
        let setup = URLSessionConfiguration.default
        setup.timeoutIntervalForRequest = 25
        setup.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 200 << 20)
        return URLSession(configuration: setup)
    }()

    static func data(from url: URL, fresh: Bool = false, asPhone: Bool = false) async throws -> Data {
        var request = URLRequest(url: url)
        if fresh { request.cachePolicy = .reloadRevalidatingCacheData }
        if asPhone { request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent") }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else { throw Failure("ردّ الموقع برمز \(status). حاول لاحقًا.") }
        return data
    }
}
