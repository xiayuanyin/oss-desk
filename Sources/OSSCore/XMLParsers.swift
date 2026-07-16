import Foundation

struct BucketListPage {
    let buckets: [OSSBucket]
    let isTruncated: Bool
    let nextMarker: String?
}

enum BucketListParser {
    static func parse(_ data: Data) throws -> BucketListPage {
        let delegate = BucketParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { throw OSSCoreError.malformedXML }
        return BucketListPage(
            buckets: delegate.buckets,
            isTruncated: delegate.value("IsTruncated") == "true",
            nextMarker: delegate.value("NextMarker")
        )
    }
}

private final class BucketParserDelegate: NSObject, XMLParserDelegate {
    var buckets: [OSSBucket] = []
    private var currentElement = ""
    private var text = ""
    private var inBucket = false
    private var bucketFields: [String: String] = [:]
    private var rootFields: [String: String] = [:]

    func value(_ name: String) -> String? { rootFields[name] }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        text = ""
        if elementName == "Bucket" { inBucket = true; bucketFields = [:] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if inBucket, elementName != "Bucket" { bucketFields[elementName] = value }
        if elementName == "Bucket" {
            buckets.append(OSSBucket(
                name: bucketFields["Name"] ?? "",
                location: bucketFields["Location"] ?? "",
                endpoint: bucketFields["ExtranetEndpoint"] ?? "",
                creationDate: bucketFields["CreationDate"] ?? ""
            ))
            inBucket = false
        } else if !inBucket, !value.isEmpty {
            rootFields[elementName] = value
        }
        currentElement = ""
        text = ""
    }
}

struct ObjectListPage {
    let objects: [OSSObject]
    let prefixes: [String]
    let isTruncated: Bool
    let nextMarker: String?
}

enum ObjectListParser {
    static func parse(_ data: Data) throws -> ObjectListPage {
        let delegate = ObjectParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { throw OSSCoreError.malformedXML }
        return ObjectListPage(
            objects: delegate.objects,
            prefixes: delegate.prefixes,
            isTruncated: delegate.rootFields["IsTruncated"] == "true",
            nextMarker: delegate.rootFields["NextMarker"]
        )
    }
}

private final class ObjectParserDelegate: NSObject, XMLParserDelegate {
    var objects: [OSSObject] = []
    var prefixes: [String] = []
    var rootFields: [String: String] = [:]
    private var text = ""
    private var inContents = false
    private var inCommonPrefixes = false
    private var fields: [String: String] = [:]

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        text = ""
        if elementName == "Contents" { inContents = true; fields = [:] }
        if elementName == "CommonPrefixes" { inCommonPrefixes = true; fields = [:] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if (inContents || inCommonPrefixes), elementName != "Contents", elementName != "CommonPrefixes" {
            fields[elementName] = value
        }
        if elementName == "Contents" {
            objects.append(OSSObject(
                key: fields["Key"] ?? "",
                size: Int64(fields["Size"] ?? "0") ?? 0,
                lastModified: fields["LastModified"] ?? "",
                etag: (fields["ETag"] ?? "").replacingOccurrences(of: "\"", with: "")
            ))
            inContents = false
        } else if elementName == "CommonPrefixes" {
            if let prefix = fields["Prefix"], !prefix.isEmpty { prefixes.append(prefix) }
            inCommonPrefixes = false
        } else if !inContents, !inCommonPrefixes, !value.isEmpty {
            rootFields[elementName] = value
        }
        text = ""
    }
}

enum OSSFailureParser {
    static func parse(_ data: Data) throws -> String {
        let delegate = FailureParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { throw OSSCoreError.malformedXML }
        let code = delegate.fields["Code"] ?? "OSS error"
        let message = delegate.fields["Message"] ?? "Unknown error"
        let requestID = delegate.fields["RequestId"].map { " [RequestId: \($0)]" } ?? ""
        return "\(code): \(message)\(requestID)"
    }
}

struct OSSCNAME: Equatable {
    let domain: String
    let status: String
}

enum CNAMEListParser {
    static func parse(_ data: Data) throws -> [OSSCNAME] {
        let delegate = CNAMEParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { throw OSSCoreError.malformedXML }
        return delegate.cnames
    }
}

enum BucketACLParser {
    static func parse(_ data: Data) throws -> String {
        let delegate = SingleValueParserDelegate(element: "Grant")
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), let value = delegate.value, !value.isEmpty else {
            throw OSSCoreError.malformedXML
        }
        return value
    }
}

private final class SingleValueParserDelegate: NSObject, XMLParserDelegate {
    private let element: String
    private var isReading = false
    private var text = ""
    var value: String?

    init(element: String) {
        self.element = element
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == element { isReading = true; text = "" }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isReading { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == element {
            value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            isReading = false
        }
    }
}

private final class CNAMEParserDelegate: NSObject, XMLParserDelegate {
    var cnames: [OSSCNAME] = []
    private var inCNAME = false
    private var fields: [String: String] = [:]
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        text = ""
        if elementName == "Cname" { inCNAME = true; fields = [:] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if inCNAME, elementName != "Cname" { fields[elementName] = value }
        if elementName == "Cname" {
            if let domain = fields["Domain"], !domain.isEmpty {
                cnames.append(OSSCNAME(domain: domain, status: fields["Status"] ?? ""))
            }
            inCNAME = false
        }
        text = ""
    }
}

private final class FailureParserDelegate: NSObject, XMLParserDelegate {
    var fields: [String: String] = [:]
    private var currentElement = ""
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        fields[elementName] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        currentElement = ""
        text = ""
    }
}
