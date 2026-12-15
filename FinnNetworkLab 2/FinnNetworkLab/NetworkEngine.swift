import Foundation

/// Uses URLSession with macOS default URL loading behavior. This is NOT a packet-level VPN detector.
/// The IP result identifies this session's HTTP egress only. App-specific proxies may differ.
actor NetworkEngine {
    private let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        session = URLSession(configuration: config)
    }

    func identity() async throws -> IPIdentity {
        guard let url = URL(string: "https://ipwho.is/") else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let result = try JSONDecoder().decode(IPIdentity.self, from: data)
        guard result.ip != nil else { throw URLError(.cannotParseResponse) }
        return result
    }

    func probe() async -> ProbeResult {
        // Small HTTP request through the same URLSession used for IP identification.
        guard let url = URL(string: "https://www.cloudflare.com/cdn-cgi/trace") else { return ProbeResult(latency: nil, bytes: 0, seconds: 0) }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let start = ProcessInfo.processInfo.systemUptime
        do {
            let (data, response) = try await session.data(for: request)
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return ProbeResult(latency: nil, bytes: 0, seconds: elapsed) }
            return ProbeResult(latency: elapsed * 1000, bytes: data.count, seconds: elapsed)
        } catch { return ProbeResult(latency: nil, bytes: 0, seconds: ProcessInfo.processInfo.systemUptime - start) }
    }

    /// Small POST to a public test endpoint. It may be unsupported or rate-limited.
    /// Upload is opt-in because it sends real traffic and consumes quota.
    func upload(limitMB: Int) async -> Double? {
        let bytes = min(max(limitMB, 1), 10) * 1_000_000
        guard let url = URL(string: "https://speed.cloudflare.com/__up") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let payload = Data(repeating: 0x5a, count: bytes)
        let start = ProcessInfo.processInfo.systemUptime
        do {
            let (_, response) = try await session.upload(for: request, from: payload)
            let duration = ProcessInfo.processInfo.systemUptime - start
            guard (response as? HTTPURLResponse)?.statusCode == 200, duration > 0 else { return nil }
            return Double(bytes) * 8 / duration / 1_000_000
        } catch { return nil }
    }

    /// Runs latency probes while a bounded download is active. Values measure HTTP
    /// completion time, not ICMP latency or raw TCP retransmissions.
    func loadedDownload(limitMB: Int, probeCount: Int = 8) async -> (Double?, [Double]) {
        async let throughput = download(limitMB: limitMB)
        var latencies: [Double] = []
        for _ in 0..<probeCount {
            if let value = await probe().latency { latencies.append(value) }
            try? await Task.sleep(for: .milliseconds(120))
        }
        return (await throughput, latencies)
    }

    func download(limitMB: Int) async -> Double? {
        // Bounded download, intended as a rough single-transfer estimate, NOT a certified speedtest.
        // Public endpoint behavior may change or rate-limit; failures are reported as unmeasured.
        let bytes = min(max(limitMB, 1), 30) * 1_000_000
        guard let url = URL(string: "https://speed.cloudflare.com/__down?bytes=\(bytes)") else { return nil }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let start = ProcessInfo.processInfo.systemUptime
        do {
            let (data, response) = try await session.data(for: request)
            let duration = ProcessInfo.processInfo.systemUptime - start
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count >= bytes / 2, duration > 0 else { return nil }
            return Double(data.count) * 8 / duration / 1_000_000
        } catch { return nil }
    }
}

struct Scoring {
    static func percentile(_ input: [Double], _ fraction: Double) -> Double? {
        guard !input.isEmpty else { return nil }
        let values = input.sorted()
        let index = min(values.count - 1, max(0, Int(ceil(Double(values.count) * fraction)) - 1))
        return values[index]
    }
    static func score(latency: Double?, p95: Double?, success: Double, speed: Double?) -> (Int, String) {
        // Transparent heuristic score, not an external IP reputation or residential classification.
        guard let latency, let p95 else { return (0, "无有效 HTTP 响应；网络质量无法评分") }
        let latencyScore = max(0, 100 - max(0, latency - 30) * 0.32)
        let tailScore = max(0, 100 - max(0, p95 - latency) * 0.65)
        let reliability = min(100, max(0, success * 100))
        let speedScore = speed.map { min(100, max(0, 30 * log10(1 + $0))) }
        let weighted: Double
        let note: String
        if let speedScore {
            weighted = 0.30 * latencyScore + 0.25 * tailScore + 0.30 * reliability + 0.15 * speedScore
            note = "延迟30% · 尾延迟25% · 成功率30% · 下载15%；仅 HTTP 测量"
        } else {
            weighted = (0.30 * latencyScore + 0.25 * tailScore + 0.30 * reliability) / 0.85
            note = "未完成下载测试；按已测 HTTP 指标重新归一化，可信度较低"
        }
        return (Int(min(100, max(0, weighted)).rounded()), note)
    }
}
