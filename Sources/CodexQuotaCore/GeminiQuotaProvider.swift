import Foundation

public struct GeminiQuotaProvider: RateLimitProvider {
    public let source: QuotaSource = .gemini
    private let executable: URL

    public init?() {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let directories = path.split(separator: ":").map(String.init) +
            [NSHomeDirectory() + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        guard let path = directories.map({ $0 + "/agy" }).first(where: FileManager.default.isExecutableFile) else { return nil }
        executable = URL(fileURLWithPath: path)
    }

    public func fetch() async throws -> RawQuotaSnapshot {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["usage", "--json"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let timeout = Task {
            try await Task.sleep(for: .seconds(20))
            if process.isRunning { process.terminate() }
        }
        defer { timeout.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    do {
                        let data = try output.fileHandleForReading.readToEnd()
                        process.waitUntilExit()
                        guard process.terminationStatus == 0 else {
                            throw RateLimitProviderError.processExited(process.terminationStatus)
                        }
                        guard let data else { throw RateLimitProviderError.noQuotaData }
                        continuation.resume(returning: try Self.parse(data))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    private struct Response: Decodable {
        let status: String
        let command: Command
        struct Command: Decodable { let data: Payload }
        struct Payload: Decodable { let groups: [Group] }
        struct Group: Decodable { let buckets: [Bucket] }
        struct Bucket: Decodable {
            let id: String
            let remainingFraction: Double?
            let resetTime: String?
        }
    }

    static func parse(_ data: Data) throws -> RawQuotaSnapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(Response.self, from: data)
        guard response.status == "SUCCESS" else { throw RateLimitProviderError.noQuotaData }
        let buckets = response.command.data.groups.flatMap(\.buckets)
        let windows = try [("gemini-5h", 300), ("gemini-weekly", 10_080)].compactMap { id, minutes -> RawQuotaWindow? in
            guard let bucket = buckets.first(where: { $0.id == id }) else { return nil }
            guard let fraction = bucket.remainingFraction, (0...1).contains(fraction) else {
                throw RateLimitProviderError.protocolViolation("Invalid Gemini quota")
            }
            let reset = try bucket.resetTime.map { try Date($0, strategy: .iso8601) }
            return .init(windowMinutes: minutes, usedPercent: 100 - Int((fraction * 100).rounded()), resetsAt: reset)
        }
        guard !windows.isEmpty else { throw RateLimitProviderError.noQuotaData }
        return .init(windows: windows, capturedAt: .now)
    }

    public func updates() async -> AsyncThrowingStream<RawQuotaSnapshot, Error> { .init { $0.finish() } }
    public func stop() async {}
}
