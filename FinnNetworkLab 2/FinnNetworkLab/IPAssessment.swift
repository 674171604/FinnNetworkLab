import Foundation

/// An evidence assessment, not a certification of residential or "native" status.
struct IPAssessment: Codable {
    var category: String
    var confidence: String
    var registrationVsGeo: String
    var sourceAgreement: String
    var warnings: [String]
    var evidenceCount: Int
}

enum IPAssessmentEngine {
    static func evaluate(ip: String, observedCountry: String, audit: IdentityAudit?,
                         classification: IPClassificationEvidence?, registry: RegistryEvidence?) -> IPAssessment {
        var warnings: [String] = []
        let classified = classification?.error == nil && classification?.queriedIP == ip
        let registered = registry?.error == nil && registry?.queriedIP == ip
        let category: String
        if classified, classification?.mobile == true { category = "移动网络（第三方标记）" }
        else if classified, classification?.datacenter == true { category = "数据中心（第三方标记）" }
        else if classified, classification?.companyType?.lowercased().contains("isp") == true {
            category = "ISP 网络（住宅未证实）"
        } else { category = "未判定（不能推定住宅）" }
        if !classified { warnings.append("网络分类服务不可用或返回无效证据。") }
        if !registered { warnings.append("RDAP 注册证据缺失。") }
        if classified && classification?.proxy == true { warnings.append("第三方数据库标记为代理。") }
        if classified && classification?.vpn == true { warnings.append("第三方数据库标记为 VPN。") }
        if classified && classification?.tor == true { warnings.append("第三方数据库标记为 Tor。") }
        let registrationVsGeo: String
        if let registeredCountry = registry?.country?.uppercased(), !registeredCountry.isEmpty,
           let observed = normalizedCountry(observedCountry) {
            registrationVsGeo = registeredCountry == observed ? "注册国家与出口定位一致（不证明原生）" : "注册国家与出口定位不一致（不证明广播）"
            if registeredCountry != observed { warnings.append("注册地与定位地不同；可能是数据库口径、跨境分配或地址使用地变化。") }
        } else { registrationVsGeo = "国家字段不可直接比较或证据不足" }
        let agreement: String
        if let audit = audit {
            agreement = audit.agreement
        } else { agreement = "未完成多源出口核验" }
        let count = (classified ? 1 : 0) + (registered ? 1 : 0) + (audit == nil ? 0 : 1)
        warnings.append("住宅、原生、广播不是本工具可以单凭 RDAP 和单一分类源确证的属性。")
        return IPAssessment(category: category, confidence: "有限：网络类型仅有单一分类来源", registrationVsGeo: registrationVsGeo,
                            sourceAgreement: agreement, warnings: warnings, evidenceCount: count)
    }

    private static func normalizedCountry(_ value: String) -> String? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if v.count == 2 && v.allSatisfy({ $0.isASCII && $0.isLetter }) { return v }
        // The primary IP identity API commonly returns English country names.
        return ["UNITED STATES":"US", "JAPAN":"JP", "CHINA":"CN", "SINGAPORE":"SG", "HONG KONG":"HK",
                "TAIWAN":"TW", "GERMANY":"DE", "UNITED KINGDOM":"GB", "SOUTH KOREA":"KR", "CANADA":"CA",
                "AUSTRALIA":"AU", "FRANCE":"FR", "NETHERLANDS":"NL" ][v]
    }
}
