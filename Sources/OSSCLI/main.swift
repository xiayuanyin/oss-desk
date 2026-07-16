import Foundation
import OSSCore

private struct CLIOutput<T: Encodable>: Encodable {
    let ok: Bool
    let data: T
}

private struct CLIError: Encodable {
    let ok = false
    let error: String
}

private struct OperationResult: Codable {
    let completed: [String]
}

private struct Arguments {
    let command: String
    let options: [String: [String]]

    init(_ values: [String]) throws {
        guard let command = values.first else { throw OSSCoreError.invalidArgument(Arguments.usage) }
        self.command = command
        var options: [String: [String]] = [:]
        var index = 1
        while index < values.count {
            let token = values[index]
            guard token.hasPrefix("--"), index + 1 < values.count else {
                throw OSSCoreError.invalidArgument("Invalid argument: \(token)\n\n\(Arguments.usage)")
            }
            options[String(token.dropFirst(2)), default: []].append(values[index + 1])
            index += 2
        }
        self.options = options
    }

    func required(_ name: String) throws -> String {
        guard let value = options[name]?.last, !value.isEmpty else {
            throw OSSCoreError.invalidArgument("Missing --\(name).")
        }
        return value
    }

    func values(_ name: String) -> [String] { options[name] ?? [] }
    func value(_ name: String) -> String? { options[name]?.last }

    static let usage = """
    Usage:
      oss-cli buckets
      oss-cli list --bucket NAME [--prefix PATH] [--endpoint URL]
      oss-cli upload --bucket NAME --file PATH [--key OBJECT_KEY] [--endpoint URL]
      oss-cli download --bucket NAME --destination DIR --key OBJECT_KEY [--key OBJECT_KEY ...] [--endpoint URL]
      oss-cli url --bucket NAME --key OBJECT_KEY [--key OBJECT_KEY ...] [--endpoint URL]
      oss-cli delete --bucket NAME --key OBJECT_KEY [--key OBJECT_KEY ...] [--endpoint URL]

    Environment: OSS_KEY, OSS_SECRET, optional OSS_ENDPOINT
    """
}

@main
struct OSSCLI {
    static func main() async {
        do {
            let arguments = try Arguments(Array(CommandLine.arguments.dropFirst()))
            if ["help", "--help", "-h"].contains(arguments.command) {
                FileHandle.standardOutput.write(Data((Arguments.usage + "\n").utf8))
                return
            }
            let credentials = try OSSCredentials.fromEnvironment()
            let client = try OSSClient(credentials: credentials)

            switch arguments.command {
            case "buckets":
                try printJSON(CLIOutput(ok: true, data: await client.listBuckets()))
            case "list":
                let page = try await client.listObjects(
                    bucket: arguments.required("bucket"),
                    prefix: arguments.value("prefix") ?? "",
                    endpoint: arguments.value("endpoint")
                )
                try printJSON(CLIOutput(ok: true, data: page))
            case "upload":
                let filePath = try arguments.required("file")
                let file = URL(fileURLWithPath: filePath)
                let key = arguments.value("key") ?? file.lastPathComponent
                try await client.upload(
                    bucket: arguments.required("bucket"),
                    file: file,
                    key: key,
                    endpoint: arguments.value("endpoint")
                )
                try printJSON(CLIOutput(ok: true, data: OperationResult(completed: [key])))
            case "download":
                let bucket = try arguments.required("bucket")
                let directory = URL(fileURLWithPath: try arguments.required("destination"), isDirectory: true)
                let keys = arguments.values("key")
                guard !keys.isEmpty else { throw OSSCoreError.invalidArgument("At least one --key is required.") }
                for key in keys {
                    let destination = directory.appendingPathComponent(Self.safeFileName(for: key))
                    try await client.download(bucket: bucket, key: key, destination: destination, endpoint: arguments.value("endpoint"))
                }
                try printJSON(CLIOutput(ok: true, data: OperationResult(completed: keys)))
            case "url":
                let keys = arguments.values("key")
                guard !keys.isEmpty else { throw OSSCoreError.invalidArgument("At least one --key is required.") }
                let links = try await client.downloadLinks(
                    bucket: arguments.required("bucket"),
                    keys: keys,
                    endpoint: arguments.value("endpoint")
                )
                try printJSON(CLIOutput(ok: true, data: links))
            case "delete":
                let keys = arguments.values("key")
                guard !keys.isEmpty else { throw OSSCoreError.invalidArgument("At least one --key is required.") }
                try await client.delete(bucket: arguments.required("bucket"), keys: keys, endpoint: arguments.value("endpoint"))
                try printJSON(CLIOutput(ok: true, data: OperationResult(completed: keys)))
            default:
                throw OSSCoreError.invalidArgument("Unknown command: \(arguments.command)\n\n\(Arguments.usage)")
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if let data = try? JSONEncoder().encode(CLIError(error: message)) {
                FileHandle.standardError.write(data)
                FileHandle.standardError.write(Data("\n".utf8))
            }
            Foundation.exit(1)
        }
    }

    private static func safeFileName(for key: String) -> String {
        let name = key.split(separator: "/").last.map(String.init) ?? key
        return name.isEmpty ? "download" : name
    }

    private static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(value))
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
}
