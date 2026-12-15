import Foundation

struct IdentityEvidence: Codable, Identifiable {
    var id: String { source }
    let source: String
    let ip: String?
    let country: String?
    let city: String?
    let asn: String?
    let organization: String?
    let error: String?
}

struct IdentityAudit: Codable {
    let evidence: [IdentityEvidence]
    let agreement: String
    let confidence: Int
    let classification: String
    let classificationNote: String
}

private struct IPAPIResponse: Decodable {
    let ip: String?
    let city: String?
    let country_name: String?
    let org: String?
    let asn: String?
}

private struct CloudflareTrace {
    let ip: String?
    let country: String?
    init(_ text: String) {
        let pairs = text.split(separator: "\n").compactMap { line -> (String, String)? in
            let parts = line.split(separator: "=", maxSplits: 1)
            return parts.count == 2 ? (String(parts[0]), String(parts[1])) : nil
        }
        let dict = Dictionary(pairs, uniquingKeysWith: { first, _ in first })
        ip = dict["ip"]
        country = dict["loc"]
    }
}

actor IdentityAuditor {
    private let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 9
        config.timeoutIntervalForResource = 12
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }
    private func fetch(_ urlString: String) async throws -> Data {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json, text/plain", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
    private func source0() async -> IdentityEvidence {
        var records: [IdentityEvidence] = []
        do {
            let data = try await fetch("https://ipwho.is/")
            let value = try JSONDecoder().decode(IPIdentity.self, from: data)
            records.append(.init(source: "ipwho.is", ip: value.ip, country: value.country, city: value.city, asn: value.connection?.asn.map { "AS\($0)" }, organization: value.connection?.isp ?? value.connection?.org, error: nil))
        } catch { records.append(.init(source: "ipwho.is", ip: nil, country: nil, city: nil, asn: nil, organization: nil, error: error.localizedDescription)) }
        return records[0]
    }
    private func source1() async -> IdentityEvidence {
        var records: [IdentityEvidence] = []
        do {
            let data = try await fetch("https://ipapi.co/json/")
            let value = try JSONDecoder().decode(IPAPIResponse.self, from: data)
            records.append(.init(source: "ipapi.co", ip: value.ip, country: value.country_name, city: value.city, asn: value.asn, organization: value.org, error: nil))
        } catch { records.append(.init(source: "ipapi.co", ip: nil, country: nil, city: nil, asn: nil, organization: nil, error: error.localizedDescription)) }
        return records[0]
    }
    private func source2() async -> IdentityEvidence {
        var records: [IdentityEvidence] = []
        do {
            let data = try await fetch("https://www.cloudflare.com/cdn-cgi/trace")
            let value = CloudflareTrace(String(decoding: data, as: UTF8.self))
            records.append(.init(source: "Cloudflare Trace", ip: value.ip, country: value.country, city: nil, asn: nil, organization: nil, error: nil))
        } catch { records.append(.init(source: "Cloudflare Trace", ip: nil, country: nil, city: nil, asn: nil, organization: nil, error: error.localizedDescription)) }
        return records[0]
    }
    private struct Address: Decodable { let ip: String }
    private func address(_ url: String, name: String) async -> IdentityEvidence {
        do {
            let data = try await fetch(url)
            let v = try JSONDecoder().decode(Address.self, from: data)
            return .init(source: name, ip: v.ip, country: nil, city: nil, asn: nil, organization: nil, error: nil)
        } catch { return .init(source: name, ip: nil, country: nil, city: nil, asn: nil, organization: nil, error: error.localizedDescription) }
    }
    func run() async -> IdentityAudit {
        var records: [IdentityEvidence] = []
        async let a = source0()
        async let b = source1()
        async let c = source2()
        async let d = address("https://api.ipify.org?format=json", name: "IPv4 · ipify")
        async let e = address("https://api6.ipify.org?format=json", name: "IPv6 · ipify")
        records = await [a,b,c,d,e]
        let ips = records.filter { !$0.source.contains("ipify") }.compactMap(\.ip).filter { !$0.isEmpty }
        let distinct = Set(ips)
        let agreement: String
        let confidence: Int
        if ips.count < 2 { agreement = "数据不足：至少需要两个来源成功"; confidence = 25 }
        else if distinct.count == 1 { agreement = "\(ips.count) 个来源的出口 IP 一致"; confidence = ips.count == 3 ? 90 : 70 }
        else { agreement = "出口 IP 不一致（可能存在分流、IPv4/IPv6 差异或出口轮换）"; confidence = 15 }
        return IdentityAudit(evidence: records, agreement: agreement, confidence: confidence,
                             classification: "未判定", classificationNote: "住宅/机房需要授权的网络类型数据库；原生/广播没有统一行业标准。ASN 和组织名称只能作为线索，不能作为确证。")
    }
}
