# Finn Network Lab v0.7 — IP 证据综合评估

## 本次新增
- 新增 `IPAssessmentEngine`，将现有出口核验、ipapi.is 分类和 RDAP 注册证据汇总成一份可解释报告。
- 识别证据缺失、第三方 VPN/Proxy/Tor 标记；分类只依据已获取的字段，不把未知当作否。
- 对可比较的国家字段提示“注册国家与出口定位一致/不一致”，明确这**不能证明**原生或广播。
- 评估结果写入历史记录；旧版历史 JSON 的新字段可选，保持兼容。
- UI 新增 IP 综合证据评估区域，显示证据覆盖、警告和判断限制。

## 已有功能
无需订阅、不接管 VPN。当前 URLSession HTTP 出口检测、多源 IP 对照、RDAP 注册信息、延迟、下载、可选上传、负载延迟、试验性网络质量评分、历史记录与 JSON 导出。

## 构建
在 Mac 安装 Xcode 与 XcodeGen (`brew install xcodegen`)，在工程根目录运行 `xcodegen generate`，打开 `FinnNetworkLab.xcodeproj` 选择 My Mac。部署目标 macOS 14+，Liquid Glass 取决于所用 SDK 与系统支持。

## 重要限制
- 此版本**尚未经过 macOS / Xcode 实机编译验证**；需要用户在 Mac 上反馈编译与运行日志。
- IP 网络类型目前只有一个第三方分类来源；RDAP 是注册信息，**不是**独立的住宅分类数据库。住宅、原生/广播不能可靠确证，报告不会提供虚构的高置信度结论。
- 现有出口测试走 URLSession；浏览器私有代理、TUN、规则分流可能走不同路径。
- 第三方 API 可能限流、收费、调整字段或服务条款。IP 情报请求会将目标 IP 暴露给查询服务。
- 网络质量分是未校准的启发式分数，不等于专业认证测速。历史文件位于 `~/Library/Application Support/FinnNetworkLab/history.json`。
