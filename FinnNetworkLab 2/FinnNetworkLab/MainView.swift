import SwiftUI
import Charts
import UniformTypeIdentifiers

private enum Screen: String, CaseIterable, Identifiable {
    case overview = "概览", history = "历史记录", about = "检测说明"
    var id: String { rawValue }
    var icon: String { switch self { case .overview: "waveform.path.ecg"; case .history: "clock.arrow.circlepath"; case .about: "info.circle" } }
}

struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @State private var screen: Screen? = .overview
    @State private var selection: UUID?
    @State private var showExporter = false
    private func flag(_ value: Bool?) -> String { value.map { $0 ? "是" : "否" } ?? "未知" }

    var body: some View {
        NavigationSplitView {
            List(selection: $screen) {
                Section("NETWORK LAB") {
                    ForEach(Screen.allCases) { item in Label(item.rawValue, systemImage: item.icon).tag(item) }
                }
            }
            .navigationSplitViewColumnWidth(min: 205, ideal: 220)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    Image(systemName: "circle.hexagongrid.fill").foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Finn Network Lab").font(.caption).bold()
                        Text("Current Network Intelligence").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(12)
            }
        } detail: {
            Group {
                switch screen ?? .overview {
                case .overview: overview
                case .history: history
                case .about: about
                }
            }
            .navigationTitle((screen ?? .overview).rawValue)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { model.test() } label: { Label(model.running ? "检测中" : "开始检测", systemImage: "play.fill") }
                        .disabled(model.running)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .tint(.cyan)
        .alert("检测提示", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("知道了") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("当前网络").font(.largeTitle.bold())
                        Text("检测 Mac 当前 URLSession 请求的实际 HTTP 出口").foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.running { ProgressView().controlSize(.small) }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Button { model.test() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "speedometer").font(.title2)
                            Text(model.running ? "正在检测当前网络" : "开始新一轮网络检测").font(.headline)
                            Spacer()
                            Image(systemName: "arrow.right.circle.fill")
                        }.padding(12).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large).tint(.blue).disabled(model.running)
                    Text(model.running ? model.progress : "切换节点后点击此处；每轮重新建立连接，不复用上次结果。").font(.callout).foregroundStyle(.secondary)
                    if model.running {
                        ProgressView()
                        if let live = model.liveIdentity {
                            Text(live.ip ?? "未知").font(.system(size: 30, weight: .bold, design: .monospaced)).textSelection(.enabled)
                            Text("\(live.country ?? "未知") · \(live.city ?? "未知") · \(live.asn ?? "未知")").foregroundStyle(.secondary)
                            if let previous = model.previousIP {
                                Text(previous == live.ip ? "与上轮出口相同（不同节点可能共用出口）" : "出口已变化 · 上轮 \(previous)").font(.callout).foregroundStyle(previous == live.ip ? Color.orange : Color.green)
                            }
                        }
                        if let audit = model.liveAudit {
                            ForEach(audit.evidence.filter { $0.source.contains("ipify") }) { item in
                                Text("\(item.source)：\(item.ip ?? "未连通或未测得")").font(.caption).textSelection(.enabled)
                            }
                        }
                        if let median = Scoring.percentile(model.liveLatencies, 0.5) {
                            Text("实时 HTTP 中位延迟：\(Int(median)) ms · \(model.liveLatencies.count) 个有效样本").font(.callout.monospacedDigit())
                        }
                    }
                }.padding(18).glassPanel()
                if let sample = model.latest {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("当前 HTTP 公网出口", systemImage: "globe.americas.fill").font(.subheadline).foregroundStyle(.secondary)
                            Text(sample.ip).font(.system(size: 31, weight: .semibold, design: .rounded)).textSelection(.enabled)
                            Text("\(sample.country) · \(sample.city)").font(.title3)
                            Text("\(sample.asn)  ·  \(sample.isp)").foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .center, spacing: 5) {
                            Text("综合网络评分").foregroundStyle(.secondary)
                            Text(sample.qualityScoreV2?.total.map { String($0) } ?? "—").font(.system(size: 60, weight: .semibold, design: .rounded)).contentTransition(.numericText())
                            Text(sample.qualityScoreV2?.grade ?? "未评级").font(.headline)
                            if let quality = sample.qualityScoreV2 {
                                Text("覆盖率 \(Int((quality.coverage * 100).rounded()))% · 满分 100").font(.caption).foregroundStyle(.secondary)
                            }
                        }.frame(width: 205)
                    }.padding(24).glassPanel()
                    HStack(spacing: 12) {
                        metric("HTTP 中位延迟", sample.latencyMedian.map { String(format: "%.0f ms", $0) } ?? "未测得", "timer")
                        metric("P95 尾延迟", sample.latencyP95.map { String(format: "%.0f ms", $0) } ?? "未测得", "waveform.path")
                        metric("HTTP 成功率", String(format: "%.0f%%", sample.successRate * 100), "checkmark.circle")
                        metric("单次下载吞吐", sample.downloadMbps.map { String(format: "%.1f Mbps", $0) } ?? "未测得", "arrow.down.circle")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Label("扩展质量检测", systemImage: "chart.xyaxis.line").font(.headline)
                        HStack(spacing: 12) {
                            metric("上传吞吐", sample.uploadMbps.map { String(format: "%.1f Mbps", $0) } ?? "未测得", "arrow.up.circle")
                            metric("负载中位延迟", sample.loadedLatencyMedian.map { String(format: "%.0f ms", $0) } ?? "未测得", "waveform")
                            metric("负载 P95", sample.loadedLatencyP95.map { String(format: "%.0f ms", $0) } ?? "未测得", "timer")
                            metric("负载延迟增量", sample.bufferbloatMs.map { String(format: "+%.0f ms", $0) } ?? "未测得", "speedometer")
                        }
                        Text(sample.qualityConfidence ?? "旧版记录：无扩展质量数据").font(.caption).foregroundStyle(.secondary)
                        ForEach(sample.measurementNotes ?? [], id: \.self) { note in
                            Text("• " + note).font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(18).glassPanel()
                    VStack(alignment: .leading, spacing: 12) {
                        Label("IP 属性", systemImage: "network.badge.shield.half.filled").font(.headline)
                        Text(sample.networkType).font(.title3)
                        Text("住宅、机房、原生/广播及 IP 信誉需要额外可信数据源验证；当前版本不猜测。").foregroundStyle(.secondary)
                        if let audit = sample.identityAudit {
                            Divider()
                            Label("多源出口核验", systemImage: "checkmark.shield").font(.headline)
                            Text(audit.agreement).font(.subheadline)
                            Text("出口一致性置信度：\(audit.confidence)/100（启发式指标，非 IP 信誉分）")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(audit.evidence) { item in
                                HStack(alignment: .top) {
                                    Text(item.source).frame(width: 118, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.ip ?? "查询失败").font(.system(.callout, design: .monospaced))
                                        if let org = item.organization { Text(org).font(.caption).foregroundStyle(.secondary) }
                                        if let error = item.error { Text(error).font(.caption).foregroundStyle(.orange) }
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 3)
                            }
                            Text("IP 网络类型：\(audit.classification)").font(.subheadline.bold())
                            Text(audit.classificationNote).font(.caption).foregroundStyle(.secondary)
                        }
                        if let assessment = sample.ipAssessment {
                            Divider()
                            Label("IP 综合证据评估 · v0.7", systemImage: "checkmark.shield").font(.headline)
                            Text(assessment.category).font(.subheadline.bold())
                            Text("证据覆盖：\(assessment.evidenceCount)/3 · \(assessment.confidence)")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(assessment.registrationVsGeo).font(.caption)
                            Text("多源出口：\(assessment.sourceAgreement)").font(.caption)
                            ForEach(assessment.warnings, id: \.self) { warning in
                                Label(warning, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if let classification = sample.classificationEvidence {
                            Divider()
                            Label("IP 网络属性 · 第三方证据", systemImage: "server.rack").font(.headline)
                            Text(classification.networkCategory).font(.subheadline.bold())
                            Text("来源：\(classification.source) · \(classification.confidence)")
                                .font(.caption).foregroundStyle(.secondary)
                            Text("归属公司：\(classification.companyName ?? "未提供") · 类型：\(classification.companyType ?? "未提供")")
                                .font(.caption)
                            HStack(spacing: 12) {
                                Text("机房：\(flag(classification.datacenter))")
                                Text("移动：\(flag(classification.mobile))")
                                Text("VPN：\(flag(classification.vpn))")
                                Text("代理：\(flag(classification.proxy))")
                                Text("Tor：\(flag(classification.tor))")
                            }.font(.caption).foregroundStyle(.secondary)
                            if let error = classification.error { Text(error).font(.caption).foregroundStyle(.orange) }
                            Text(classification.interpretation).font(.caption).foregroundStyle(.secondary)
                        }
                        if let registry = sample.registryEvidence {
                            Divider()
                            Label("IP 注册信息 · RDAP", systemImage: "doc.text.magnifyingglass").font(.headline)
                            Text("地址段：\(registry.startAddress ?? "未知") – \(registry.endAddress ?? "未知")")
                                .font(.caption.monospaced()).textSelection(.enabled)
                            Text("登记名称：\(registry.networkName ?? "未知") · 注册编号：\(registry.handle ?? "未知")")
                                .font(.caption).textSelection(.enabled)
                            Text("登记国家：\(registry.country ?? "未提供")（不等于实际出口地理位置）")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(registry.registrationEvents, id: \.self) { event in
                                Text(event).font(.caption2).foregroundStyle(.secondary)
                            }
                            if let error = registry.error { Text(error).font(.caption).foregroundStyle(.orange) }
                            Text(registry.interpretation).font(.caption).foregroundStyle(.secondary)
                        }
                        Divider()
                        Label("检测路径", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
                        Text(sample.pathNote).foregroundStyle(.secondary)
                        if let path = sample.pathAudit {
                            Divider()
                            Label("路径复核", systemImage: "point.topleft.down.curvedto.point.bottomright.up").font(.headline)
                            Text(path.status).font(.subheadline)
                            Text("开始：\(path.firstIP) · 结束：\(path.lastIP ?? "未知")").font(.caption.monospaced()).textSelection(.enabled)
                            Text("系统代理：\(path.before.mode) → \(path.after.mode)").font(.caption).foregroundStyle(.secondary)
                        }
                        if let quality = sample.qualityScoreV2 {
                            Divider()
                            Label("评分构成", systemImage: "chart.bar.xaxis").font(.headline)
                            Text("测量覆盖率：\(Int(quality.coverage * 100))% · \(quality.warning)").font(.caption).foregroundStyle(.secondary)
                            ForEach(quality.dimensions) { dimension in
                                HStack {
                                    Text(dimension.name).frame(width: 95, alignment: .leading)
                                    ProgressView(value: Double(dimension.points ?? 0), total: 100).opacity(dimension.points == nil ? 0.25 : 1)
                                    Text(dimension.points.map { "\($0) 分" } ?? "未测")
                                        .font(.caption.monospacedDigit()).frame(width: 65, alignment: .trailing)
                                }
                                Text(dimension.evidence).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Text(sample.scoreNote).font(.caption).foregroundStyle(.secondary)
                    }.padding(20).glassPanel()
                    HStack {
                        Text("上次检测：\(sample.date.formatted(date: .abbreviated, time: .standard))").foregroundStyle(.secondary)
                        Spacer()
                        Button("查看历史对比") { screen = .history }
                    }.font(.callout)
                } else if !model.running {
                    ContentUnavailableView("准备检测当前网络", systemImage: "network", description: Text("不需要机场订阅。保持当前代理连接，点击上方「开始新一轮网络检测」。"))
                        .frame(maxWidth: .infinity, minHeight: 280).glassPanel()
                }
            }.padding(26).frame(maxWidth: 1050)
        }.background(background)
    }
    private func metric(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 21, weight: .semibold, design: .rounded)).minimumScaleFactor(0.65).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16).glassPanel()
    }
    private var history: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("历史检测").font(.largeTitle.bold())
            Text("每次切换节点后重新检测，记录独立快照。相同出口 IP 不代表同一节点。").foregroundStyle(.secondary)
            Table(model.history, selection: $selection) {
                TableColumn("时间") { item in Text(item.date, style: .date).font(.caption) }
                TableColumn("名称", value: \.label)
                TableColumn("出口 IP", value: \.ip)
                TableColumn("地区", value: \.country)
                TableColumn("评分") { item in Text(item.qualityScoreV2?.total.map { String($0) } ?? "—").monospacedDigit() }
                TableColumn("延迟") { item in Text(item.latencyMedian.map { String(format:"%.0f ms",$0) } ?? "—") }
                TableColumn("下载") { item in Text(item.downloadMbps.map { String(format:"%.1f Mbps",$0) } ?? "—") }
            }
            if let id = selection, let item = model.history.first(where: { $0.id == id }) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(item.label) · \(item.ip)").bold()
                        Text(item.scoreNote).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("设为当前查看") { model.latest = item; screen = .overview }
                }.padding(14).glassPanel()
            }
            HStack {
                Text("\(model.history.count) 次检测 · 记录仅保存在本机").foregroundStyle(.secondary)
                Spacer()
                ShareLink(item: model.exportJSON() ?? URL(fileURLWithPath: "/dev/null")) { Label("导出 JSON", systemImage: "square.and.arrow.up") }.disabled(model.history.isEmpty)
            }
        }.padding(26).background(background)
    }
    private var about: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("检测方法与限制").font(.largeTitle.bold())
                Group {
                    detail("出口 IP", "通过 ipwho.is 获取当前 URLSession HTTP 请求的出口 IP、地区和 ASN。地理位置为数据库推断，可能不准确。")
                    detail("HTTP 响应", "通过 Cloudflare HTTP 测试地址发起 12 次小请求，计算中位数、P95 和请求成功率；这是 HTTP 往返耗时，不是 ICMP Ping。")
                    detail("下载速度", "从公共测速端点下载限制大小的数据，测量单次 HTTP 传输吞吐；不等同于多线程 Speedtest 或线路最大带宽。")
                    detail("扩展检测", "v0.4 增加路径前后复核和多维评分；v0.3 增加可选上传、下载期间 HTTP 延迟与负载延迟增量；这是应用层近似测量。未经过严格校准前，新增指标不纳入原评分。")
                    detail("评分", "采用公开的启发式加权公式。不同地区和测试时间会影响结果；尚未建立科学校准基准，不能视作权威评级。")
                    detail("代理路径", "URLSession 可能使用系统代理，但不会自动继承浏览器扩展或所有应用内部的代理。TUN、PAC 和分流规则可能导致不同网站出口不一致。")
                    detail("IP 属性", "v0.6 新增可选第三方 IP 分类证据。机房、移动、代理和 VPN 标记来自数据库推断；住宅、原生/广播仍不能由单一来源证明。")
                }
            }.padding(26).frame(maxWidth: 950)
        }.background(background)
    }
    private func detail(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 7) { Text(title).font(.headline); Text(body).foregroundStyle(.secondary) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(18).glassPanel()
    }
    private var background: some View {
        LinearGradient(colors: [Color.cyan.opacity(0.09), Color.clear, Color.blue.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
    }
}

private struct GlassPanel: ViewModifier {
    func body(content: Content) -> some View {
        content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.10)))
    }
}
private extension View { func glassPanel() -> some View { modifier(GlassPanel()) } }

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        Form {
            Stepper("HTTP 请求次数：\(model.settings.probeCount)", value: $model.settings.probeCount, in: 5...40)
            Stepper("单次下载流量上限：\(model.settings.downloadLimitMB) MB", value: $model.settings.downloadLimitMB, in: 1...30)
            Toggle("测量下载期间的 HTTP 延迟", isOn: $model.settings.enableLoadedLatency)
            Toggle("启用上传测速（会消耗额外流量）", isOn: $model.settings.enableUpload)
            if model.settings.enableUpload {
                Stepper("上传数据上限：\(model.settings.uploadLimitMB) MB", value: $model.settings.uploadLimitMB, in: 1...10)
            }
            Text("公共测速端点可能拒绝或限制上传；负载延迟是 HTTP 请求耗时的近似值，不等同于 ICMP Bufferbloat 标准测试。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width: 460)
    }
}
