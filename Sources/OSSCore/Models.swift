import Foundation

public struct OSSCredentials: Sendable {
    public let accessKey: String
    public let secret: String

    public init(accessKey: String, secret: String) {
        self.accessKey = accessKey
        self.secret = secret
    }

    public static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) throws -> OSSCredentials {
        guard let accessKey = environment["OSS_KEY"], !accessKey.isEmpty,
              let secret = environment["OSS_SECRET"], !secret.isEmpty else {
            throw OSSCoreError.missingCredentials
        }
        return OSSCredentials(accessKey: accessKey, secret: secret)
    }
}

public struct OSSBucket: Codable, Hashable, Sendable, Identifiable {
    public var id: String { name }
    public let name: String
    public let location: String
    public let endpoint: String
    public let creationDate: String

    public init(name: String, location: String, endpoint: String, creationDate: String) {
        self.name = name
        self.location = location
        self.endpoint = endpoint
        self.creationDate = creationDate
    }
}

public struct OSSObject: Codable, Hashable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let size: Int64
    public let lastModified: String
    public let etag: String

    public init(key: String, size: Int64, lastModified: String, etag: String) {
        self.key = key
        self.size = size
        self.lastModified = lastModified
        self.etag = etag
    }
}

public struct OSSObjectPage: Codable, Sendable {
    public let objects: [OSSObject]
    public let prefixes: [String]

    public init(objects: [OSSObject], prefixes: [String]) {
        self.objects = objects
        self.prefixes = prefixes
    }
}

public struct OSSDownloadLink: Codable, Hashable, Sendable {
    public let key: String
    public let url: String
    public let domain: String
    public let isCustomDomain: Bool

    public init(key: String, url: String, domain: String, isCustomDomain: Bool) {
        self.key = key
        self.url = url
        self.domain = domain
        self.isCustomDomain = isCustomDomain
    }
}

public enum OSSCoreError: LocalizedError, Sendable {
    case missingCredentials
    case invalidEndpoint(String)
    case bucketNotFound(String)
    case invalidResponse
    case requestFailed(status: Int, message: String)
    case malformedXML
    case invalidArgument(String)
    case bucketNotPublic(String)

    public var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "Missing OSS_KEY or OSS_SECRET in the environment."
        case .invalidEndpoint(let value):
            return "Invalid OSS endpoint: \(value)"
        case .bucketNotFound(let name):
            return "Bucket not found: \(name)"
        case .invalidResponse:
            return "OSS returned an invalid response."
        case .requestFailed(let status, let message):
            return "OSS request failed (HTTP \(status)): \(message)"
        case .malformedXML:
            return "OSS returned malformed XML."
        case .invalidArgument(let message):
            return message
        case .bucketNotPublic(let name):
            return "Bucket \(name) is not public. No download link was generated."
        }
    }
}
