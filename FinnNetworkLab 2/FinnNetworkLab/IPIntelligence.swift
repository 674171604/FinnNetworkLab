import Foundation

/// Registry information is ownership evidence, not proof of residential access or geographic routing.
struct RegistryEvidence: Codable {
    var source: String = "RDAP (rdap.org bootstrap)"
    var queriedIP: String
    var networkName: String?
    var handle: String?
    var startAddress: String?
    var endAddress: String?
    var country: String?
    var registryURL: String?
    var registrationEvents: [String]
    var remarks: [String]
    var error: String?
    var interpretation: String
}

private struct RDAPNetwork: Decodable {
    let name: String?
    let handle: String?
    let startAddress: String?
    let endAddress: String?
    let country: String?
    let links: [RDAPLink]?
    let events: [RDAPEvent]?
    let remarks: [RDAPRemark]?
}
private struct RDAPLink: Decodable { let href: String?; let rel: String? }
private struct RDAPEvent: Decodable { let eventAction: String?; let eventDate: String? }
private struct RDAPRemark: Decodable { let description: [String]? }

actor IPIntelligence {
    private let session: URLSession
    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    func lookup(ip: String) async -> RegistryEvidence {
        var evidence = RegistryEvidence(queriedIP: ip, registrationEvents: [], remarks: [],
            interpretation: "RDAP 仅说明地址段登记信息。住宅、数据中心、移动网络、原生/广播仍需独立且可信的网络分类及路由证据。")
        // Avoid turning a user-controlled IP string into an arbitrary network URL.
        let isIPv4 = ip.split(separator: ".").count == 4 && ip.split(separator: ".").allSatisfy {
            $0.allSatisfy(\.isNumber) && (Int($0).map { (0...255).contains($0) } ?? false)
        }
        let isIPv6 = ip.contains(":") && ip.allSatisfy { $0.isHexDigit || $0 == ":" || $0 == "." }
        guard isIPv4 || isIPv6,
              let url = URL(string: "https://rdap.org/ip/\(ip)") else {
            evidence.error = "无效或无法识别的公网 IP"
            return evidence
        }
        do {
            var request = URLRequest(url: url)
            request.setValue("application/rdap+json, application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let record = try JSONDecoder().decode(RDAPNetwork.self, from: data)
            evidence.networkName = record.name
            evidence.handle = record.handle
            evidence.startAddress = record.startAddress
            evidence.endAddress = record.endAddress
            evidence.country = record.country
            evidence.registryURL = record.links?.first(where: { $0.rel == "self" })?.href
            evidence.registrationEvents = (record.events ?? []).prefix(5).map { "\($0.eventAction ?? "事件") · \($0.eventDate ?? "未知日期")" }
            evidence.remarks = (record.remarks ?? []).flatMap { $0.description ?? [] }.prefix(4).map { $0 }
        } catch {
            evidence.error = "RDAP 查询未完成：\(error.localizedDescription)"
        }
        return evidence
    }
}
