import CryptoKit
import Foundation

public actor OSSClient {
    private let credentials: OSSCredentials
    private let serviceEndpoint: URL
    private let session: URLSession

    public init(
        credentials: OSSCredentials,
        endpoint: String = ProcessInfo.processInfo.environment["OSS_ENDPOINT"] ?? "https://oss-cn-hangzhou.aliyuncs.com",
        session: URLSession = .shared
    ) throws {
        guard let url = URL(string: endpoint), url.scheme != nil, url.host != nil else {
            throw OSSCoreError.invalidEndpoint(endpoint)
        }
        self.credentials = credentials
        self.serviceEndpoint = url
        self.session = session
    }

    public func listBuckets() async throws -> [OSSBucket] {
        var buckets: [OSSBucket] = []
        var marker: String?

        repeat {
            var query = [("max-keys", "1000")]
            if let marker, !marker.isEmpty { query.append(("marker", marker)) }
            let request = try signedRequest(method: "GET", endpoint: serviceEndpoint, query: query)
            let data = try await perform(request)
            let page = try BucketListParser.parse(data)
            buckets.append(contentsOf: page.buckets)
            marker = page.isTruncated ? page.nextMarker : nil
        } while marker != nil

        return buckets.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func listObjects(bucket: String, prefix: String = "", endpoint: String? = nil) async throws -> OSSObjectPage {
        let bucketEndpoint = try await resolveEndpoint(bucket: bucket, explicitEndpoint: endpoint)
        var objects: [OSSObject] = []
        var prefixes: [String] = []
        var marker: String?

        repeat {
            var query: [(String, String?)] = [
                ("delimiter", "/"),
                ("max-keys", "1000"),
                ("prefix", prefix)
            ]
            if let marker, !marker.isEmpty { query.append(("marker", marker)) }
            let request = try signedRequest(
                method: "GET",
                endpoint: bucketEndpoint,
                bucket: bucket,
                query: query
            )
            let data = try await perform(request)
            let page = try ObjectListParser.parse(data)
            objects.append(contentsOf: page.objects)
            prefixes.append(contentsOf: page.prefixes)
            marker = page.isTruncated ? page.nextMarker : nil
        } while marker != nil

        return OSSObjectPage(objects: objects, prefixes: Array(Set(prefixes)).sorted())
    }

    public func upload(bucket: String, file: URL, key: String, endpoint: String? = nil) async throws {
        let bucketEndpoint = try await resolveEndpoint(bucket: bucket, explicitEndpoint: endpoint)
        var request = try signedRequest(
            method: "PUT",
            endpoint: bucketEndpoint,
            bucket: bucket,
            key: key,
            contentType: "application/octet-stream"
        )
        request.setValue(String(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0), forHTTPHeaderField: "Content-Length")
        let (_, response) = try await session.upload(for: request, fromFile: file)
        try validate(response: response, data: nil)
    }

    public func download(bucket: String, key: String, destination: URL, endpoint: String? = nil) async throws {
        let bucketEndpoint = try await resolveEndpoint(bucket: bucket, explicitEndpoint: endpoint)
        let request = try signedRequest(method: "GET", endpoint: bucketEndpoint, bucket: bucket, key: key)
        let (temporaryURL, response) = try await session.download(for: request)
        try validate(response: response, data: nil)

        let directory = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
    }

    public func downloadLinks(
        bucket: String,
        keys: [String],
        endpoint: String? = nil
    ) async throws -> [OSSDownloadLink] {
        guard !keys.isEmpty else { return [] }

        let bucketEndpoint = try await resolveEndpoint(bucket: bucket, explicitEndpoint: endpoint)
        let aclRequest = try signedRequest(
            method: "GET",
            endpoint: bucketEndpoint,
            bucket: bucket,
            query: [("acl", nil)]
        )
        let acl = try BucketACLParser.parse(await perform(aclRequest))
        guard acl == "public-read" || acl == "public-read-write" else {
            throw OSSCoreError.bucketNotPublic(bucket)
        }

        let cnameRequest = try signedRequest(
            method: "GET",
            endpoint: bucketEndpoint,
            bucket: bucket,
            query: [("cname", nil)]
        )
        let cnames = (try? await perform(cnameRequest)).flatMap { try? CNAMEListParser.parse($0) } ?? []
        let customDomain = cnames.first {
            $0.status.isEmpty || $0.status.caseInsensitiveCompare("Enabled") == .orderedSame
        }?.domain
        let linkEndpoint: URL
        if let customDomain {
            let value = customDomain.contains("://") ? customDomain : "https://\(customDomain)"
            guard let url = URL(string: value), url.host != nil else {
                throw OSSCoreError.invalidEndpoint(customDomain)
            }
            linkEndpoint = url
        } else {
            linkEndpoint = bucketEndpoint
        }

        return try keys.map { key in
            var components = URLComponents(url: linkEndpoint, resolvingAgainstBaseURL: false)
            components?.percentEncodedPath = "/" + Self.percentEncodedPath(key)
            components?.query = nil
            guard let url = components?.url else {
                throw OSSCoreError.invalidEndpoint(linkEndpoint.absoluteString)
            }
            return OSSDownloadLink(
                key: key,
                url: url.absoluteString,
                domain: url.host ?? "",
                isCustomDomain: customDomain != nil
            )
        }
    }

    public func delete(bucket: String, keys: [String], endpoint: String? = nil) async throws {
        guard !keys.isEmpty else { return }
        let bucketEndpoint = try await resolveEndpoint(bucket: bucket, explicitEndpoint: endpoint)

        for chunkStart in stride(from: 0, to: keys.count, by: 1000) {
            let chunk = keys[chunkStart..<min(chunkStart + 1000, keys.count)]
            let xml = "<Delete><Quiet>true</Quiet>" + chunk.map {
                "<Object><Key>\(Self.xmlEscaped($0))</Key></Object>"
            }.joined() + "</Delete>"
            let body = Data(xml.utf8)
            let request = try signedRequest(
                method: "POST",
                endpoint: bucketEndpoint,
                bucket: bucket,
                query: [("delete", nil)],
                body: body,
                contentType: "application/xml",
                includeContentMD5: true
            )
            _ = try await perform(request)
        }
    }

    private func resolveEndpoint(bucket: String, explicitEndpoint: String?) async throws -> URL {
        if let explicitEndpoint {
            guard let url = URL(string: Self.normalizedEndpoint(explicitEndpoint, bucket: bucket)), url.host != nil else {
                throw OSSCoreError.invalidEndpoint(explicitEndpoint)
            }
            return url
        }

        guard let info = try await listBuckets().first(where: { $0.name == bucket }) else {
            throw OSSCoreError.bucketNotFound(bucket)
        }
        let value = info.endpoint.isEmpty ? "https://\(bucket).\(info.location).aliyuncs.com" : info.endpoint
        guard let url = URL(string: Self.normalizedEndpoint(value, bucket: bucket)), url.host != nil else {
            throw OSSCoreError.invalidEndpoint(value)
        }
        return url
    }

    private static func normalizedEndpoint(_ value: String, bucket: String) -> String {
        let withScheme = value.contains("://") ? value : "https://\(value)"
        guard var components = URLComponents(string: withScheme), let host = components.host else { return withScheme }
        if !host.hasPrefix("\(bucket).") { components.host = "\(bucket).\(host)" }
        return components.url?.absoluteString ?? withScheme
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
        return data
    }

    private func validate(response: URLResponse, data: Data?) throws {
        guard let http = response as? HTTPURLResponse else { throw OSSCoreError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = data.flatMap { try? OSSFailureParser.parse($0) }
                ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw OSSCoreError.requestFailed(status: http.statusCode, message: message)
        }
    }

    private func signedRequest(
        method: String,
        endpoint: URL,
        bucket: String? = nil,
        key: String = "",
        query: [(String, String?)] = [],
        body: Data? = nil,
        contentType: String? = nil,
        includeContentMD5: Bool = false,
        now: Date = Date()
    ) throws -> URLRequest {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.percentEncodedPath = key.isEmpty ? "/" : "/" + Self.percentEncodedPath(key)
        components?.percentEncodedQuery = query.isEmpty ? nil : query
            .map { name, value in
                let encodedName = Self.percentEncodedQueryValue(name)
                return value.map { "\(encodedName)=\(Self.percentEncodedQueryValue($0))" } ?? encodedName
            }
            .joined(separator: "&")
        guard let url = components?.url else { throw OSSCoreError.invalidEndpoint(endpoint.absoluteString) }

        let date = Self.httpDateFormatter.string(from: now)
        let contentMD5: String
        if includeContentMD5, let body {
            contentMD5 = Data(Insecure.MD5.hash(data: body)).base64EncodedString()
        } else {
            contentMD5 = ""
        }
        let canonicalQuery = query.filter { Self.signedQueryNames.contains($0.0) }
            .sorted { $0.0 < $1.0 }.map { name, value in
            value.map { "\(name)=\($0)" } ?? name
        }.joined(separator: "&")
        let resourcePath = bucket.map { "/\($0)/\(key)" } ?? "/"
        let canonicalResource = canonicalQuery.isEmpty ? resourcePath : "\(resourcePath)?\(canonicalQuery)"
        let stringToSign = [method, contentMD5, contentType ?? "", date, canonicalResource].joined(separator: "\n")
        let keyData = SymmetricKey(data: Data(credentials.secret.utf8))
        let signature = Data(HMAC<Insecure.SHA1>.authenticationCode(for: Data(stringToSign.utf8), using: keyData)).base64EncodedString()

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(date, forHTTPHeaderField: "Date")
        request.setValue("OSS \(credentials.accessKey):\(signature)", forHTTPHeaderField: "Authorization")
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if !contentMD5.isEmpty { request.setValue(contentMD5, forHTTPHeaderField: "Content-MD5") }
        return request
    }

    private static let httpDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter
    }()

    private static let signedQueryNames: Set<String> = [
        "acl", "append", "bucketInfo", "cname", "comp", "cors", "delete",
        "encryption", "group", "lifecycle", "link", "live", "location",
        "logging", "objectInfo", "partNumber", "policy", "position",
        "qos", "referer", "replication", "replicationLocation", "replicationProgress",
        "requestPayment", "response-cache-control", "response-content-disposition",
        "response-content-encoding", "response-content-language", "response-content-type",
        "response-expires", "restore", "security-token", "stat", "style", "styleName",
        "symlink", "tagging", "torrent", "uploadId", "uploads", "versionId",
        "versioning", "versions", "website", "worm", "x-oss-process"
    ]

    private static func percentEncodedPath(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func percentEncodedQueryValue(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: ":#[]@!$&'()*+,;=/?")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func xmlEscaped(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
