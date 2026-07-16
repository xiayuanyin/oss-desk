import OSSCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            bucketSidebar
        } detail: {
            fileBrowser
        }
        .frame(minWidth: 900, minHeight: 560)
        .toolbar { toolbar }
        .alert("OSS 操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "未知错误")
        }
        .confirmationDialog(
            "删除所选文件？",
            isPresented: $model.isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("删除 \(model.selectedObjectKeys.count) 个文件", role: .destructive) {
                Task { await model.deleteSelected() }
            }
        } message: {
            Text("文件将从 OSS 永久删除，此操作无法撤销。")
        }
        .task { await model.loadBuckets() }
    }

    private var bucketSidebar: some View {
        List(selection: bucketSelection) {
            Section("BUCKETS") {
                ForEach(model.buckets) { bucket in
                    Label(bucket.name, systemImage: "shippingbox")
                        .tag(bucket.name)
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 320)
        .navigationTitle("OSS")
        .overlay {
            if model.buckets.isEmpty, !model.isWorking {
                ContentUnavailableView("没有 Bucket", systemImage: "shippingbox", description: Text("当前账号没有可访问的 Bucket"))
            }
        }
    }

    private var fileBrowser: some View {
        VStack(spacing: 0) {
            pathBar
            Divider()
            if model.selectedBucket == nil {
                ContentUnavailableView("选择 Bucket", systemImage: "sidebar.left")
            } else if model.items.isEmpty, !model.isWorking {
                ContentUnavailableView("此处为空", systemImage: "folder", description: Text("可将文件拖到这里上传"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                objectList
            }
            Divider()
            statusBar
        }
        .background(Color(nsColor: .textBackgroundColor))
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.upload(urls: urls) }
            return true
        }
    }

    private var pathBar: some View {
        HStack(spacing: 3) {
            Button {
                model.open(prefix: "")
            } label: {
                Image(systemName: "shippingbox")
            }
            .buttonStyle(.plain)
            .help("Bucket 根目录")

            ForEach(model.breadcrumbPrefixes, id: \.prefix) { item in
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Button(item.name) { model.open(prefix: item.prefix) }
                    .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
    }

    private var objectList: some View {
        List(model.items, selection: $model.selection) { item in
            objectRow(item)
                .tag(item.id)
        }
        .listStyle(.inset)
    }

    @ViewBuilder
    private func objectRow(_ item: BrowserItem) -> some View {
        if item.isFolder {
            objectRowContent(item)
                .onTapGesture(count: 2) {
                    model.open(prefix: item.key)
                }
        } else {
            objectRowContent(item)
        }
    }

    private func objectRowContent(_ item: BrowserItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.isFolder ? "folder.fill" : fileIcon(for: item.key))
                .foregroundStyle(item.isFolder ? Color.accentColor : .secondary)
                .frame(width: 22)
            Text(displayName(for: item.key))
                .lineLimit(1)
            Spacer()
            if case .object(let object) = item {
                Text(ByteCountFormatter.string(fromByteCount: object.size, countStyle: .file))
                    .foregroundStyle(.secondary)
                    .frame(width: 90, alignment: .trailing)
                Text(formattedDate(object.lastModified))
                    .foregroundStyle(.secondary)
                    .frame(width: 145, alignment: .trailing)
            } else {
                Button {
                    model.open(prefix: item.key)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.plain)
                .help("打开文件夹")
                .frame(width: 20)
            }
        }
        .contentShape(Rectangle())
        .frame(height: 28)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if model.isWorking {
                ProgressView().controlSize(.small)
            }
            Text(model.status)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if !model.selection.isEmpty {
                Text("已选择 \(model.selectedObjectKeys.count) 个文件")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                Task { await model.loadObjects() }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .help("刷新")
            .disabled(model.selectedBucket == nil || model.isWorking)

            Button(action: model.chooseAndUpload) {
                Label("上传", systemImage: "square.and.arrow.up")
            }
            .help("上传文件")
            .disabled(model.selectedBucket == nil || model.isWorking)

            Button(action: model.chooseAndDownload) {
                Label("下载", systemImage: "square.and.arrow.down")
            }
            .help("下载所选文件")
            .disabled(model.selectedObjectKeys.isEmpty || model.isWorking)

            Button(action: model.copyDownloadLinks) {
                Label("复制下载链接", systemImage: "link")
            }
            .help("复制公网下载链接")
            .disabled(model.selectedObjectKeys.isEmpty || model.isWorking)

            Button(role: .destructive) {
                model.isDeleteConfirmationPresented = true
            } label: {
                Label("删除", systemImage: "trash")
            }
            .help("删除所选文件")
            .disabled(model.selectedObjectKeys.isEmpty || model.isWorking)
        }
    }

    private var bucketSelection: Binding<String?> {
        Binding(
            get: { model.selectedBucketName },
            set: { value in model.selectBucket(value) }
        )
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )
    }

    private func displayName(for key: String) -> String {
        let trimmed = key.hasSuffix("/") ? String(key.dropLast()) : key
        return trimmed.split(separator: "/").last.map(String.init) ?? key
    }

    private func fileIcon(for key: String) -> String {
        switch URL(fileURLWithPath: key).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "gif", "webp", "heic": "photo"
        case "mp4", "mov", "mkv", "avi": "film"
        case "zip", "gz", "tar", "7z": "archivebox"
        case "pdf": "doc.richtext"
        case "swift", "js", "ts", "py", "rb", "go", "java", "json", "xml": "chevron.left.forwardslash.chevron.right"
        default: "doc"
        }
    }

    private func formattedDate(_ value: String) -> String {
        guard let date = Self.ossDateFormatter.date(from: value) else { return value }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private static let ossDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
