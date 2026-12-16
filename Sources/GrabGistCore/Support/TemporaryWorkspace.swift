import Foundation

/// A private folder (mode 0700) for one extraction. Screenshots can hold
/// secrets, so files are written 0600 and the folder is deleted afterwards.
public struct TemporaryWorkspace: Sendable {
    public let url: URL

    public init(prefix: String = "GrabGist") throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "\(prefix)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        self.url = url
    }

    @discardableResult
    public func write(_ data: Data, named name: String) throws -> URL {
        let file = url.appending(path: name)
        guard FileManager.default.createFile(
            atPath: file.path(percentEncoded: false),
            contents: data,
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return file
    }

    public func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
