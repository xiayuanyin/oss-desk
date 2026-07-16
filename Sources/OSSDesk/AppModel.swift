import AppKit
import Foundation
import OSSCore

struct OperationResult: Decodable {
    let completed: [String]
}

enum BrowserItem: Identifiable, Hashable {
    case folder(String)
    case object(OSSObject)

    var id: String {
        switch self {
        case .folder(let prefix): "folder:\(prefix)"
        case .object(let object): "object:\(object.key)"
        }
    }

    var key: String {
        switch self {
        case .folder(let prefix): prefix
        case .object(let object): object.key
        }
    }

    var isFolder: Bool {
        if case .folder = self { return true }
        return false
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var buckets: [OSSBucket] = []
    @Published var selectedBucketName: String?
    @Published var prefix = ""
    @Published var items: [BrowserItem] = []
    @Published var selection: Set<String> = []
    @Published var isWorking = false
    @Published var status = "正在连接 OSS..."
    @Published var errorMessage: String?
    @Published var isDeleteConfirmationPresented = false

    private let runner = CLIRunner()

    var selectedBucket: OSSBucket? {
        buckets.first { $0.name == selectedBucketName }
    }

    var selectedObjectKeys: [String] {
        items.compactMap { item in
            guard selection.contains(item.id), case .object(let object) = item else { return nil }
            return object.key
        }
    }

    var breadcrumbPrefixes: [(name: String, prefix: String)] {
        var running = ""
        return prefix.split(separator: "/").map { component in
            running += "\(component)/"
            return (String(component), running)
        }
    }

    func loadBuckets() async {
        await perform(status: "正在读取 Bucket...") {
            let loaded = try await runner.run(["buckets"], as: [OSSBucket].self)
            buckets = loaded
            if selectedBucketName == nil || !loaded.contains(where: { $0.name == selectedBucketName }) {
                selectedBucketName = loaded.first?.name
                prefix = ""
            }
            if selectedBucket != nil {
                try await loadObjectsCommand()
            } else {
                items = []
                status = "没有可用的 Bucket"
            }
        }
    }

    func selectBucket(_ name: String?) {
        guard selectedBucketName != name else { return }
        selectedBucketName = name
        prefix = ""
        selection = []
        Task { await loadObjects() }
    }

    func loadObjects() async {
        await perform(status: "正在读取文件...") {
            try await loadObjectsCommand()
        }
    }

    func open(prefix newPrefix: String) {
        prefix = newPrefix
        selection = []
        Task { await loadObjects() }
    }

    func upload(urls: [URL]) async {
        guard let bucket = selectedBucket else { return }
        let files = urls.filter { url in
            (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        guard !files.isEmpty else {
            errorMessage = "请选择文件，文件夹上传暂不支持。"
            return
        }

        await perform(status: "正在上传 0 / \(files.count)...") {
            for (index, file) in files.enumerated() {
                status = "正在上传 \(index + 1) / \(files.count): \(file.lastPathComponent)"
                var arguments = bucketArguments(command: "upload", bucket: bucket)
                arguments += ["--file", file.path, "--key", prefix + file.lastPathComponent]
                _ = try await runner.run(arguments, as: OperationResult.self)
            }
            try await loadObjectsCommand()
            status = "已上传 \(files.count) 个文件"
        }
    }

    func chooseAndUpload() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        Task { await upload(urls: panel.urls) }
    }

    func chooseAndDownload() {
        guard let bucket = selectedBucket, !selectedObjectKeys.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "下载到此处"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let keys = selectedObjectKeys
        Task {
            await perform(status: "正在下载 \(keys.count) 个文件...") {
                var arguments = bucketArguments(command: "download", bucket: bucket)
                arguments += ["--destination", destination.path]
                for key in keys { arguments += ["--key", key] }
                _ = try await runner.run(arguments, as: OperationResult.self)
                status = "已下载 \(keys.count) 个文件"
            }
        }
    }

    func copyDownloadLinks() {
        guard let bucket = selectedBucket else { return }
        let keys = selectedObjectKeys
        guard !keys.isEmpty else { return }
        Task {
            await perform(status: "正在生成下载链接...") {
                var arguments = bucketArguments(command: "url", bucket: bucket)
                for key in keys { arguments += ["--key", key] }
                let links = try await runner.run(arguments, as: [OSSDownloadLink].self)
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(links.map(\.url).joined(separator: "\n"), forType: .string)
                let source = links.first?.isCustomDomain == true ? "自有域名" : "OSS 域名"
                status = "已复制 \(links.count) 个公网下载链接（\(source)）"
            }
        }
    }

    func deleteSelected() async {
        guard let bucket = selectedBucket else { return }
        let keys = selectedObjectKeys
        guard !keys.isEmpty else { return }
        await perform(status: "正在删除 \(keys.count) 个文件...") {
            var arguments = bucketArguments(command: "delete", bucket: bucket)
            for key in keys { arguments += ["--key", key] }
            _ = try await runner.run(arguments, as: OperationResult.self)
            selection = []
            try await loadObjectsCommand()
            status = "已删除 \(keys.count) 个文件"
        }
    }

    private func loadObjectsCommand() async throws {
        guard let bucket = selectedBucket else { return }
        var arguments = bucketArguments(command: "list", bucket: bucket)
        arguments += ["--prefix", prefix]
        let page = try await runner.run(arguments, as: OSSObjectPage.self)
        items = page.prefixes.map(BrowserItem.folder) + page.objects.map(BrowserItem.object)
        selection = []
        status = "\(page.prefixes.count) 个文件夹，\(page.objects.count) 个文件"
    }

    private func bucketArguments(command: String, bucket: OSSBucket) -> [String] {
        var arguments = [command, "--bucket", bucket.name]
        if !bucket.endpoint.isEmpty { arguments += ["--endpoint", bucket.endpoint] }
        return arguments
    }

    private func perform(status workingStatus: String, operation: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        status = workingStatus
        defer { isWorking = false }
        do {
            try await operation()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            status = "操作失败"
        }
    }
}
