import XCTest
@testable import OSSCore

final class XMLParserTests: XCTestCase {
    func testParsesBucketList() throws {
        let xml = Data("""
        <ListAllMyBucketsResult>
          <IsTruncated>false</IsTruncated>
          <Buckets><Bucket><Name>media</Name><Location>oss-cn-shanghai</Location><CreationDate>2026-01-01</CreationDate><ExtranetEndpoint>oss-cn-shanghai.aliyuncs.com</ExtranetEndpoint></Bucket></Buckets>
        </ListAllMyBucketsResult>
        """.utf8)

        let result = try BucketListParser.parse(xml)
        XCTAssertEqual(result.buckets.first?.name, "media")
        XCTAssertEqual(result.buckets.first?.location, "oss-cn-shanghai")
        XCTAssertFalse(result.isTruncated)
    }

    func testParsesObjectsAndPrefixes() throws {
        let xml = Data("""
        <ListBucketResult>
          <IsTruncated>false</IsTruncated>
          <Contents><Key>docs/readme.txt</Key><LastModified>2026-01-01T00:00:00.000Z</LastModified><ETag>\"abc\"</ETag><Size>42</Size></Contents>
          <CommonPrefixes><Prefix>images/</Prefix></CommonPrefixes>
        </ListBucketResult>
        """.utf8)

        let result = try ObjectListParser.parse(xml)
        XCTAssertEqual(result.objects.first?.key, "docs/readme.txt")
        XCTAssertEqual(result.objects.first?.size, 42)
        XCTAssertEqual(result.prefixes, ["images/"])
    }

    func testParsesOSSError() throws {
        let xml = Data("<Error><Code>AccessDenied</Code><Message>Denied</Message><RequestId>123</RequestId></Error>".utf8)
        XCTAssertEqual(try OSSFailureParser.parse(xml), "AccessDenied: Denied [RequestId: 123]")
    }

    func testParsesEnabledCNAMEs() throws {
        let xml = Data("""
        <ListCnameResult>
          <Cname><Domain>cdn.example.com</Domain><Status>Enabled</Status></Cname>
          <Cname><Domain>old.example.com</Domain><Status>Disabled</Status></Cname>
        </ListCnameResult>
        """.utf8)

        XCTAssertEqual(try CNAMEListParser.parse(xml), [
            OSSCNAME(domain: "cdn.example.com", status: "Enabled"),
            OSSCNAME(domain: "old.example.com", status: "Disabled")
        ])
    }

    func testParsesPublicBucketACL() throws {
        let xml = Data("""
        <AccessControlPolicy><AccessControlList><Grant>public-read</Grant></AccessControlList></AccessControlPolicy>
        """.utf8)

        XCTAssertEqual(try BucketACLParser.parse(xml), "public-read")
    }

    func testParsesPrivateBucketACL() throws {
        let xml = Data("""
        <AccessControlPolicy><AccessControlList><Grant>private</Grant></AccessControlList></AccessControlPolicy>
        """.utf8)

        XCTAssertEqual(try BucketACLParser.parse(xml), "private")
    }
}
