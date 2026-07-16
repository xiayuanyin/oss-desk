# OSS Desk

[![macOS](https://img.shields.io/badge/macOS-14%2B-111111?logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://www.swift.org/)
[![License](https://img.shields.io/badge/license-MIT-2ea44f)](LICENSE)

OSS Desk 是一个原生 macOS 阿里云 OSS 文件管理器，同时提供可独立使用的命令行工具。桌面界面的 Bucket 浏览、上传、下载、删除和链接获取均通过内置的 `oss-cli` 执行。

![OSS Desk screenshot](docs/oss-desk.png)

## 功能

- 浏览账号下的 Bucket、目录和对象
- 拖拽或选择多个文件上传
- 多选文件批量下载和批量删除
- 获取公开对象的公网下载链接
- 优先使用 Bucket 中已启用的自有域名 CNAME
- 私有 Bucket 不生成公网链接
- 文件单击选择，文件夹双击或点击箭头进入
- CLI 统一输出 JSON，便于脚本调用

## 系统要求

- macOS 14 或更高版本
- Xcode 16 / Swift 6
- 具有相应 OSS 权限的阿里云 AccessKey

项目只面向当前 macOS，不包含其他平台的兼容代码。

## 配置凭证

OSS Desk 仅从环境变量读取凭证，不会将密钥写入应用配置或仓库：

```sh
export OSS_KEY="your-access-key-id"
export OSS_SECRET="your-access-key-secret"
```

默认使用杭州服务 endpoint 获取 Bucket 列表。需要覆盖时可以设置：

```sh
export OSS_ENDPOINT="https://oss-cn-hangzhou.aliyuncs.com"
```

从终端运行时，应用直接继承当前环境。从 Finder 启动且进程中没有凭证时，应用会读取一次 zsh 登录环境。

建议为 AccessKey 配置最小权限。根据使用的功能，通常需要 Bucket/对象列表、上传、下载、删除、读取 Bucket ACL 和读取 CNAME 的权限。

## 构建与运行

```sh
git clone https://github.com/xiayuanyin/oss-desk.git
cd oss-desk

make test
make app
open dist/OSSDesk.app
```

`make app` 会构建 Release 版本，在 `dist/OSSDesk.app` 中内置 `oss-cli`，生成应用图标并执行本地 ad-hoc 签名。

开发时可以直接运行：

```sh
make run
```

## CLI

先构建 Debug 版本：

```sh
swift build
```

常用命令：

```sh
# Bucket 列表
.build/debug/oss-cli buckets

# 浏览目录
.build/debug/oss-cli list --bucket BUCKET --prefix "folder/"

# 上传文件
.build/debug/oss-cli upload \
  --bucket BUCKET \
  --file ./photo.jpg \
  --key "images/photo.jpg"

# 批量下载
.build/debug/oss-cli download \
  --bucket BUCKET \
  --destination ~/Downloads \
  --key "images/a.jpg" \
  --key "images/b.jpg"

# 获取公开对象链接
.build/debug/oss-cli url \
  --bucket BUCKET \
  --key "images/photo.jpg"

# 批量删除
.build/debug/oss-cli delete \
  --bucket BUCKET \
  --key "images/a.jpg" \
  --key "images/b.jpg"
```

重复传入 `--key` 可以批量下载、生成链接或删除。成功响应写入 stdout，失败信息写入 stderr，并返回非零退出码。

## 公网链接规则

生成链接前会读取 Bucket ACL：

1. ACL 为 `public-read` 或 `public-read-write` 时允许生成链接。
2. 优先使用状态为 `Enabled` 的自有域名。
3. 没有可用 CNAME 时使用 Bucket 的 OSS 公网 endpoint。
4. ACL 为 `private` 时拒绝生成链接。

生成的公网 URL 不包含 `OSSAccessKeyId`、签名或过期参数。

## 项目结构

```text
Sources/
├── OSSCore/   OSS REST API、签名、XML 解析和数据模型
├── OSSCLI/    oss-cli 命令行入口
└── OSSDesk/   SwiftUI 桌面应用
Tests/         OSS XML 解析测试
Config/        macOS 应用 Info.plist
Scripts/       应用图标生成脚本
```

项目不依赖第三方库，OSS 请求基于 `URLSession`、`CryptoKit` 和 OSS REST API 实现。

## 参与贡献

欢迎提交 Issue 和 Pull Request。提交前请运行：

```sh
make test
```

## License

[MIT](LICENSE)
