import Foundation
import SwiftUI

@MainActor final class AppModel: ObservableObject {
    @Published var history: [Sample] = []
    @Published var running = false
    @Published var progress = "准备就绪"
    @Published var latest: Sample?
    @Published var errorMessage: String?
    @Published var settings = TestSettings()
    @Published var liveIdentity: IdentityEvidence?
    @Published var liveAudit: IdentityAudit?
    @Published var previousIP: String?
    @Published var liveLatencies: [Double] = []
    private var storeURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("FinnNetworkLab", isDirectory: true).appendingPathComponent("history.json")
    }
    init() { load() }
    func load() {
        guard let data = try? Data(contentsOf: storeURL), let samples = try? JSONDecoder().decode([Sample].self, from: data) else { return }
        history = samples.sorted { $0.date > $1.date }; latest = history.first
    }
    func save() {
        do {
            try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: storeURL, options: .atomic)
        } catch { errorMessage = "无法保存历史记录：\(error.localizedDescription)" }
    }
    func test() {
        guard !running else { return }
        previousIP = latest?.ip ?? history.first?.ip
        latest = nil; liveIdentity = nil; liveAudit = nil; liveLatencies = []
        running = true; errorMessage = nil
        Task {
            defer { running = false; progress = "准备就绪" }
            let engine = NetworkEngine()
            let intelligence = IPIntelligence()
            let classifier = IPClassifier()
            do {
                progress = "重新连接并识别当前出口…"
                let beforeProxy = PathInspector.snapshot()
                let audit = await IdentityAuditor().run()
                liveAudit = audit
                guard let primary = audit.evidence.first(where: { $0.ip?.isEmpty == false }), let currentIP = primary.ip else { throw URLError(.cannotConnectToHost) }
                let matching = audit.evidence.filter { $0.ip == currentIP }
                let rich = IdentityEvidence(source: primary.source, ip: currentIP,
                    country: matching.compactMap(\.country).first,
                    city: matching.compactMap(\.city).first,
                    asn: matching.compactMap(\.asn).first,
                    organization: matching.compactMap(\.organization).first, error: nil)
                liveIdentity = rich
                progress = "出口已识别；检测响应时间…"
                var samples: [Double] = []
                let count = settings.probeCount
                for index in 0..<count {
                    progress = "检测响应时间 \(index + 1)/\(count)…"
                    if let latency = await engine.probe().latency { samples.append(latency); liveLatencies = samples }
                    try? await Task.sleep(for: .milliseconds(220))
                }
                progress = "检测下载吞吐与负载响应（最多 \(settings.downloadLimitMB) MB）…"
                let (speed, loadedSamples): (Double?, [Double])
                if settings.enableLoadedLatency {
                    (speed, loadedSamples) = await engine.loadedDownload(limitMB: settings.downloadLimitMB)
                } else {
                    speed = await engine.download(limitMB: settings.downloadLimitMB)
                    loadedSamples = []
                }
                var uploadSpeed: Double? = nil
                if settings.enableUpload {
                    progress = "上传测试（最多 \(settings.uploadLimitMB) MB）…"
                    uploadSpeed = await engine.upload(limitMB: settings.uploadLimitMB)
                }
                let median = Scoring.percentile(samples, 0.5)
                let p95 = Scoring.percentile(samples, 0.95)
                let gaps = zip(samples, samples.dropFirst()).map { abs($0 - $1) }
                let jitter = gaps.isEmpty ? nil : gaps.reduce(0, +) / Double(gaps.count)
                let rate = Double(samples.count) / Double(count)
                let (score, note) = Scoring.score(latency: median, p95: p95, success: rate, speed: speed)
                let result = Sample(label: "检测 #\(history.count + 1)", ip: currentIP, country: rich.country ?? "未知", city: rich.city ?? "未知", isp: rich.organization ?? "未知", asn: rich.asn ?? "未知", networkType: "未验证（需多源 ASN / 住宅数据库）", latencyMedian: median, latencyP95: p95, jitter: jitter, successRate: rate, downloadMbps: speed, score: score, scoreNote: note, pathNote: "URLSession HTTP 出口；不保证与浏览器、TUN、其他应用一致", probes: count)
                var audited = result
                audited.identityAudit = audit
                progress = "查询 IP 注册机构 RDAP 证据…"
                if !currentIP.isEmpty {
                    let verifiedIP = currentIP
                    async let registry = intelligence.lookup(ip: verifiedIP)
                    async let classification = classifier.lookup(ip: verifiedIP)
                    audited.registryEvidence = await registry
                    audited.classificationEvidence = await classification
                    if let category = audited.classificationEvidence?.networkCategory { audited.networkType = category }
                }
                audited.ipAssessment = IPAssessmentEngine.evaluate(ip: audited.ip, observedCountry: audited.country,
                    audit: audited.identityAudit, classification: audited.classificationEvidence, registry: audited.registryEvidence)
                audited.uploadMbps = uploadSpeed
                audited.loadedLatencyMedian = Scoring.percentile(loadedSamples, 0.5)
                audited.loadedLatencyP95 = Scoring.percentile(loadedSamples, 0.95)
                if let idle = median, let loaded = audited.loadedLatencyMedian {
                    audited.bufferbloatMs = max(0, loaded - idle)
                }
                let measured = [median != nil, p95 != nil, speed != nil,
                                audited.loadedLatencyMedian != nil, uploadSpeed != nil]
                let complete = measured.filter { $0 }.count
                audited.qualityConfidence = "已完成 \(complete)/5 类测量；公共测试端点可能限速，非认证带宽"
                audited.measurementNotes = [
                    "下载和负载探针使用同一 URLSession，但目标不同；分流规则可能导致路径不同。",
                    "负载延迟仅为近似值：并发下载可能早于延迟探针结束。",
                    "上传使用公共 POST 端点，失败时标记未测得，不计为 0 Mbps。",
                    "评分沿用 v0.2 基线模型；新增指标尚未纳入评分，避免未经校准的权重。"
                ]
                progress = "复核出口 IP 与代理配置…"
                let endAudit = await IdentityAuditor().run()
                let endIP = endAudit.evidence.first(where: { $0.source == primary.source })?.ip
                let afterProxy = PathInspector.snapshot()
                let pathAudit = PathInspector.evaluate(before: beforeProxy, after: afterProxy, first: currentIP, last: endIP)
                audited.pathAudit = pathAudit
                audited.pathNote = pathAudit.status + "；系统代理：" + beforeProxy.mode
                audited.qualityScoreV2 = QualityScoring.evaluate(
                    median: median, p95: p95, jitter: jitter, success: rate,
                    download: speed, upload: uploadSpeed, loadedDelta: audited.bufferbloatMs, path: pathAudit)
                if let newScore = audited.qualityScoreV2?.total, pathAudit.exitChanged != true, !pathAudit.proxySettingsChanged {
                    audited.score = newScore
                    audited.scoreNote = "v0.4 多维试验性评分；详见各维度及覆盖率"
                } else if pathAudit.exitChanged == true || pathAudit.proxySettingsChanged {
                    audited.scoreNote = "本轮出口或代理配置变化；历史分数仅供参考，不建议排名"
                }
                audited.measurementNotes?.append("测速开始和结束各核验一次 HTTP 出口；中途的分流或切换仍可能无法发现。")
                history.insert(audited, at: 0); latest = audited; save()
            } catch { errorMessage = "检测失败：\(error.localizedDescription)。请检查网络及系统代理配置。" }
        }
    }
    func rename(_ id: UUID, to name: String) {
        guard let index = history.firstIndex(where: { $0.id == id }) else { return }
        history[index].label = name
        if latest?.id == id { latest = history[index] }
        save()
    }
    func exportJSON() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("FinnNetworkLab-Report.json")
        guard let data = try? JSONEncoder().encode(history), (try? data.write(to: url)) != nil else { return nil }
        return url
    }
}
