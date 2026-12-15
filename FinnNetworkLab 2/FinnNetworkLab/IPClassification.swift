import Foundation

/// Third-party IP intelligence is probabilistic evidence, never proof of physical access type.
struct IPClassificationEvidence: Codable {
    var source: String
    var queriedIP: String
    var networkCategory: String
    var confidence: String
    var companyName: String?
    var companyType: String?
    var datacenter: Bool?
    var mobile: Bool?
    var proxy: Bool?
    var vpn: Bool?
    var tor: Bool?
    var country: String?
    var asn: String?
    var error: String?
    var interpretation: String
}

private struct IPAPIRecord: Decodable {
    let ip: String?
    let is_datacenter: Bool?
    let is_mobile: Bool?
    let is_proxy: Bool?
    let is_vpn: Bool?
    let is_tor: Bool?
    let location: Location?
    let asn: ASN?
    let company: Company?
    struct Location: Decodable { let country_code: String? }
    struct ASN: Decodable { let asn: Int?; let org: String? }
    struct Company: Decodable { let name: String?; let type: String? }
}

actor IPClassifier {
    private let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }
    func lookup(ip: String) async -> IPClassificationEvidence {
        var evidence = IPClassificationEvidence(source: "ipapi.is (第三方分类)", queriedIP: ip,
            networkCategory: "未判定", confidence: "未获得有效分类证据",
            interpretation: "住宅/机房为第三方推断；原生/广播并非标准化 IP 属性，不能由单个数据库证明。")
        let v4 = ip.split(separator: ".", omittingEmptySubsequences: false)
        let valid4 = v4.count == 4 && v4.allSatisfy { part in
            !part.isEmpty && part.allSatisfy({ $0.isASCII && $0.isNumber }) &&
            (Int(part).map { (0...255).contains($0) } ?? false)
        }
        let valid6 = ip.contains(":") && ip.allSatisfy { $0.isASCII && ($0.isHexDigit || $0 == ":" || $0 == ".") }
        guard valid4 || valid6 else { evidence.error = "IP 格式不合法"; return evidence }
        var components = URLComponents(string: "https://api.ipapi.is/")!
        components.queryItems = [URLQueryItem(name: "q", value: ip)]
        guard let url = components.url else { evidence.error = "无法构建查询"; return evidence }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let record = try JSONDecoder().decode(IPAPIRecord.self, from: data)
            guard record.ip == ip else { evidence.error = "服务端返回的 IP 与查询不一致"; return evidence }
            evidence.datacenter = record.is_datacenter
            evidence.mobile = record.is_mobile
            evidence.proxy = record.is_proxy
            evidence.vpn = record.is_vpn
            evidence.tor = record.is_tor
            evidence.companyName = record.company?.name
            evidence.companyType = record.company?.type
            evidence.country = record.location?.country_code
            evidence.asn = record.asn?.asn.map { "AS\($0)" }
            if record.is_mobile == true { evidence.networkCategory = "移动网络（数据库标记）" }
            else if record.is_datacenter == true { evidence.networkCategory = "数据中心（数据库标记）" }
            else if record.company?.type?.lowercased().contains("isp") == true {
                evidence.networkCategory = "ISP 网络（不等于已证实住宅）"
            } else { evidence.networkCategory = "未能可靠区分住宅/机房" }
            evidence.confidence = "单一第三方来源，待交叉验证"
        } catch {
            evidence.error = "分类查询失败：\(error.localizedDescription)"
        }
        return evidence
    }
}
