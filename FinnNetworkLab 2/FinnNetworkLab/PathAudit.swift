import Foundation
import CFNetwork

/// Snapshot of the system proxy configuration, not proof of a particular app's traffic path.
struct ProxySnapshot: Codable {
    let mode: String
    let details: String
    let capturedAt: Date
}

struct PathAudit: Codable {
    let before: ProxySnapshot
    let after: ProxySnapshot
    let firstIP: String
    let lastIP: String?
    let exitChanged: Bool?
    let proxySettingsChanged: Bool
    let status: String
}

enum PathInspector {
    static func snapshot() -> ProxySnapshot {
        guard let raw = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
            return ProxySnapshot(mode: "未知", details: "无法读取系统代理设置", capturedAt: Date())
        }
        let http = (raw[kCFNetworkProxiesHTTPEnable as String] as? NSNumber)?.boolValue ?? false
        let https = (raw[kCFNetworkProxiesHTTPSEnable as String] as? NSNumber)?.boolValue ?? false
        let socks = (raw[kCFNetworkProxiesSOCKSEnable as String] as? NSNumber)?.boolValue ?? false
        let pac = (raw[kCFNetworkProxiesProxyAutoConfigEnable as String] as? NSNumber)?.boolValue ?? false
        let autoDiscovery = (raw[kCFNetworkProxiesProxyAutoDiscoveryEnable as String] as? NSNumber)?.boolValue ?? false
        let modes = [(http || https) ? "HTTP(S)" : nil, socks ? "SOCKS" : nil, pac ? "PAC" : nil, autoDiscovery ? "自动发现" : nil].compactMap { $0 }
        let mode = modes.isEmpty ? "无显式系统代理（可能使用 TUN/VPN）" : modes.joined(separator: " + ")
        // Deliberately exclude proxy credentials, PAC URLs and hostnames from persisted reports.
        return ProxySnapshot(mode: mode, details: "仅记录代理启用类型；不能证明应用请求实际路径", capturedAt: Date())
    }
    static func evaluate(before: ProxySnapshot, after: ProxySnapshot, first: String, last: String?) -> PathAudit {
        let changed = before.mode != after.mode
        let exitChanged = last.map { $0 != first }
        let status: String
        if last == nil { status = "复核失败：无法确定测试结束时的出口" }
        else if exitChanged == true { status = "警告：测试期间出口 IP 变化，结果可能混合不同线路" }
        else if changed { status = "警告：测试期间系统代理配置变化" }
        else { status = "本应用两次 HTTP 出口一致；不代表所有测速目标或其他应用均使用同一线路" }
        return PathAudit(before: before, after: after, firstIP: first, lastIP: last, exitChanged: exitChanged, proxySettingsChanged: changed, status: status)
    }
}
