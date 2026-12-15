import Foundation

struct ScoreDimension: Codable, Identifiable {
    var id: String { name }
    let name: String
    let points: Int?
    let weight: Double
    let evidence: String
}

struct QualityScore: Codable {
    let total: Int?
    let coverage: Double
    let dimensions: [ScoreDimension]
    let warning: String
    var grade: String {
        guard let total else { return "未评级" }
        switch total {
        case 90...100: return "S · 卓越"
        case 80..<90: return "A · 优秀"
        case 70..<80: return "B · 良好"
        case 60..<70: return "C · 一般"
        default: return "D · 较差"
        }
    }
}

enum QualityScoring {
    private static func clamp(_ x: Double) -> Int { Int(max(0, min(100, x)).rounded()) }
    static func evaluate(median: Double?, p95: Double?, jitter: Double?, success: Double,
                         download: Double?, upload: Double?, loadedDelta: Double?, path: PathAudit) -> QualityScore {
        let latency = median.map { clamp(100 - max(0, $0 - 25) * 0.30) }
        let stability = p95.flatMap { tail in median.map { base in
            clamp(100 * success - max(0, tail - base) * 0.38 - max(0, jitter ?? 0) * 0.30)
        }}
        let down = download.map { clamp(28 * log10(1 + max(0, $0))) }
        let up = upload.map { clamp(35 * log10(1 + max(0, $0))) }
        let loaded = loadedDelta.map { clamp(100 - max(0, $0) * 0.65) }
        let dims = [
            ScoreDimension(name: "响应延迟", points: latency, weight: 0.20, evidence: "HTTP 请求耗时中位数；非 ICMP RTT"),
            ScoreDimension(name: "稳定性", points: stability, weight: 0.30, evidence: "成功率、P95 尾延迟、连续样本波动"),
            ScoreDimension(name: "下载能力", points: down, weight: 0.20, evidence: "公共端点单次传输；非峰值带宽"),
            ScoreDimension(name: "上传能力", points: up, weight: 0.10, evidence: "可选上传，服务器响应会影响结果"),
            ScoreDimension(name: "负载响应", points: loaded, weight: 0.20, evidence: "下载并发期间 HTTP 延迟增量近似值")
        ]
        let measured = dims.filter { $0.points != nil }
        let coverage = measured.reduce(0) { $0 + $1.weight }
        let weighted = measured.reduce(0.0) { $0 + Double($1.points ?? 0) * $1.weight }
        // Do not pretend a partial test has the same validity as a complete one.
        let validPath = path.exitChanged == false && !path.proxySettingsChanged
        let score = coverage >= 0.60 && validPath && median != nil ? clamp(weighted / coverage) : nil
        let warning = path.exitChanged == true || path.proxySettingsChanged
            ? "出口或代理配置变化：本轮评分不可直接用于节点排名"
            : (path.exitChanged == nil ? "出口复核未完成，不生成综合分" : coverage < 0.60 ? "有效指标不足，不生成综合分" : coverage < 0.80 ? "部分维度未测，分数为已测指标归一化结果" : "启发式评分，非第三方认证结果")
        return QualityScore(total: score, coverage: coverage, dimensions: dims, warning: warning)
    }
}
