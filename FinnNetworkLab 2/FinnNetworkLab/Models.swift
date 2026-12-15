import Foundation

struct Sample: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var label: String
    var ip: String
    var country: String
    var city: String
    var isp: String
    var asn: String
    var networkType: String
    var latencyMedian: Double?
    var latencyP95: Double?
    var jitter: Double?
    var successRate: Double
    var downloadMbps: Double?
    var score: Int
    var scoreNote: String
    var pathNote: String
    var probes: Int
    var identityAudit: IdentityAudit? = nil
    var uploadMbps: Double? = nil
    var loadedLatencyMedian: Double? = nil
    var loadedLatencyP95: Double? = nil
    var bufferbloatMs: Double? = nil
    var qualityConfidence: String? = nil
    var measurementNotes: [String]? = nil
    var pathAudit: PathAudit? = nil
    var qualityScoreV2: QualityScore? = nil
    var registryEvidence: RegistryEvidence? = nil
    var classificationEvidence: IPClassificationEvidence? = nil
    var ipAssessment: IPAssessment? = nil
}

struct IPIdentity: Decodable {
    let ip: String?
    let country: String?
    let city: String?
    let connection: Connection?
    struct Connection: Decodable { let asn: Int?; let org: String?; let isp: String? }
}

struct ProbeResult { let latency: Double?; let bytes: Int; let seconds: Double }

struct TestSettings {
    var probeCount = 12
    var downloadLimitMB = 12
    var timeoutSeconds = 10.0
    var uploadLimitMB = 3
    var enableUpload = false
    var enableLoadedLatency = true
}
