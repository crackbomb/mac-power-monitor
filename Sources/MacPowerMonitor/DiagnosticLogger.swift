import Foundation

struct DiagnosticLogger {
    let directory: URL
    let fileManager: FileManager
    let maxTotalBytes: Int
    let maxAge: TimeInterval

    init(
        directory: URL,
        fileManager: FileManager = .default,
        maxTotalBytes: Int = 10 * 1_024 * 1_024,
        maxAge: TimeInterval = 7 * 24 * 60 * 60
    ) {
        self.directory = directory
        self.fileManager = fileManager
        self.maxTotalBytes = maxTotalBytes
        self.maxAge = maxAge
    }

    func log(_ message: String) {
        cleanupIfNeeded()

        let formatter = ISO8601DateFormatter()
        let line = "\(formatter.string(from: .now)) \(message)\n"

        guard let data = line.data(using: .utf8) else {
            return
        }

        let url = logFileURL()

        if fileManager.fileExists(atPath: url.path) {
            guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  (attributes[.referenceCount] as? NSNumber)?.intValue == 1,
                  let handle = try? FileHandle(forWritingTo: url) else {
                return
            }

            do {
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } catch {
                try? handle.close()
                return
            }
        } else {
            try? data.write(to: url, options: .withoutOverwriting)
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }

        truncateIfNeeded(at: url)
    }

    func cleanupIfNeeded() {
        let url = logFileURL()
        guard
            let attributes = try? fileManager.attributesOfItem(atPath: url.path),
            let modificationDate = attributes[.modificationDate] as? Date
        else {
            return
        }

        if Date().timeIntervalSince(modificationDate) > maxAge {
            try? fileManager.removeItem(at: url)
        }
    }

    private func logFileURL() -> URL {
        let directoryURL = directory
            .appendingPathComponent("Logs", isDirectory: true)
        try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL.appendingPathComponent("diagnostic-v2.log")
    }

    private func truncateIfNeeded(at url: URL) {
        guard
            let attributes = try? fileManager.attributesOfItem(atPath: url.path),
            let fileSize = attributes[.size] as? NSNumber,
            fileSize.intValue > maxTotalBytes,
            let data = try? Data(contentsOf: url)
        else {
            return
        }

        let tail = data.suffix(maxTotalBytes)
        try? Data(tail).write(to: url, options: .atomic)
    }
}
