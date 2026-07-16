import Foundation

struct CLIEnvelope<T: Decodable>: Decodable {
    let ok: Bool
    let data: T
}

private struct CLIErrorEnvelope: Decodable {
    let error: String
}

enum CLIRunnerError: LocalizedError {
    case executableNotFound
    case commandFailed(String)
    case invalidOutput

    var errorDescription: String? {
        switch self {
        case .executableNotFound:
            return "找不到 oss-cli。请先运行 make app，或设置 OSS_CLI_PATH。"
        case .commandFailed(let message):
            return message
        case .invalidOutput:
            return "oss-cli 返回了无法解析的数据。"
        }
    }
}

actor CLIRunner {
    private let executableURL: URL?
    private let environment: [String: String]

    init() {
        var resolvedEnvironment = ProcessInfo.processInfo.environment
        if resolvedEnvironment["OSS_KEY"] == nil || resolvedEnvironment["OSS_SECRET"] == nil {
            resolvedEnvironment.merge(Self.loginShellEnvironment()) { current, _ in current }
        }
        environment = resolvedEnvironment

        if let override = ProcessInfo.processInfo.environment["OSS_CLI_PATH"], !override.isEmpty {
            executableURL = URL(fileURLWithPath: override)
        } else if let bundled = Bundle.main.url(forResource: "oss-cli", withExtension: nil) {
            executableURL = bundled
        } else {
            let sibling = URL(fileURLWithPath: CommandLine.arguments[0])
                .deletingLastPathComponent()
                .appendingPathComponent("oss-cli")
            executableURL = FileManager.default.isExecutableFile(atPath: sibling.path) ? sibling : nil
        }
    }

    func run<T: Decodable>(_ arguments: [String], as type: T.Type) async throws -> T {
        guard let executableURL else { throw CLIRunnerError.executableNotFound }
        let process = Process()
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = executableURL
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = errors
        process.environment = environment

        try process.run()
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = (try? JSONDecoder().decode(CLIErrorEnvelope.self, from: errorData).error)
                ?? String(data: errorData, encoding: .utf8)
                ?? "oss-cli 执行失败。"
            throw CLIRunnerError.commandFailed(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard let envelope = try? JSONDecoder().decode(CLIEnvelope<T>.self, from: outputData), envelope.ok else {
            throw CLIRunnerError.invalidOutput
        }
        return envelope.data
    }

    private static func loginShellEnvironment() -> [String: String] {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lic", "/usr/bin/env -0"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return [:] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return data.split(separator: 0).reduce(into: [:]) { result, entry in
            guard let separator = entry.firstIndex(of: 61) else { return }
            let key = String(decoding: entry[..<separator], as: UTF8.self)
            let value = String(decoding: entry[entry.index(after: separator)...], as: UTF8.self)
            result[key] = value
        }
    }
}
