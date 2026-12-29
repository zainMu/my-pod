import Foundation

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }

    static func text(for error: Error) -> String { (error as? Failure)?.message ?? error.localizedDescription }
}
