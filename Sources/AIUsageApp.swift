import SwiftUI
import AppKit
import Foundation

// MARK: - 데이터 모델
struct LimitItem: Identifiable {
    let id = UUID()
    let label: String
    let percent: Double
    let resetText: String
    var inMenuBar = true  // false면 팝오버에만 표시 (예: 모델별 주간 한도)
}

struct ToolUsage: Identifiable {
    let id: String
    let name: String
    let plan: String
    let iconDomain: String
    let accentColor: Color
    var limits: [LimitItem]
    var errorMessage: String? = nil

    var maxPercent: Int? {
        let shown = limits.filter(\.inMenuBar)
        guard !shown.isEmpty else { return nil }
        return Int((shown.map(\.percent).max() ?? 0) * 100)
    }
}

// MARK: - 아이콘 로더 & 메뉴바 렌더링 (다크/라이트 자동 대응)
enum IconLoader {
    static let cacheDir: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIUsageBar")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func fetchIcon(domain: String) async -> NSImage? {
        let fileURL = cacheDir.appendingPathComponent("\(domain).png")
        if let data = try? Data(contentsOf: fileURL), let img = NSImage(data: data) {
            return monochrome(img)
        }
        guard let url = URL(string: "https://www.google.com/s2/favicons?domain=\(domain)&sz=64") else { return nil }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            try? data.write(to: fileURL)
            return NSImage(data: data).map(monochrome)
        } catch {
            return nil
        }
    }

    /// 파비콘의 배경색(모서리 픽셀)과 다른 부분만 남겨 단색 템플릿 이미지로 변환.
    /// 템플릿 이미지는 메뉴바/팝오버에서 시스템 전경색(다크 모드에서는 흰색)으로 칠해진다.
    static func monochrome(_ src: NSImage) -> NSImage {
        guard let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return src }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return src }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let bg = (Double(px[0]), Double(px[1]), Double(px[2]), Double(px[3]))
        for i in stride(from: 0, to: px.count, by: 4) {
            let dist = abs(Double(px[i]) - bg.0) + abs(Double(px[i+1]) - bg.1)
                + abs(Double(px[i+2]) - bg.2) + abs(Double(px[i+3]) - bg.3)
            let alpha = UInt8(min(255, max(0, (dist - 60) * 255 / 180)))
            px[i] = 0; px[i+1] = 0; px[i+2] = 0; px[i+3] = alpha
        }
        // 파비콘 자체의 여백을 잘라내 글리프만 남김 (정사각형 유지)
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 20 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard let full = ctx.makeImage() else { return src }
        var out = full
        if maxX >= minX {
            let side = max(maxX - minX, maxY - minY) + 1
            let cx = (minX + maxX + 1) / 2, cy = (minY + maxY + 1) / 2
            let rect = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
            out = full.cropping(to: rect.intersection(CGRect(x: 0, y: 0, width: w, height: h))) ?? full
        }
        let img = NSImage(cgImage: out, size: NSSize(width: out.width, height: out.height))
        img.isTemplate = true
        return img
    }

    static func renderMenuBarImage(tools: [ToolUsage], icons: [String: NSImage]) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let iconSize: CGFloat = 13
        let iconTextGap: CGFloat = 3
        let itemGap: CGFloat = 7
        let height: CGFloat = 18

        var totalWidth: CGFloat = 0
        let measureAttrs: [NSAttributedString.Key: Any] = [.font: font]
        for (idx, tool) in tools.enumerated() {
            let text = tool.maxPercent.map { "\($0)%" } ?? "-"
            let w = ceil((text as NSString).size(withAttributes: measureAttrs).width)
            if icons[tool.id] != nil { totalWidth += iconSize + iconTextGap }
            totalWidth += w
            if idx < tools.count - 1 { totalWidth += itemGap }
        }

        let size = NSSize(width: max(totalWidth, 20), height: height)
        let image = NSImage(size: size, flipped: false) { _ in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black
            ]
            var x: CGFloat = 0
            for (idx, tool) in tools.enumerated() {
                if let img = icons[tool.id] {
                    let y = (height - iconSize) / 2
                    img.draw(in: NSRect(x: x, y: y, width: iconSize, height: iconSize))
                    x += iconSize + iconTextGap
                }
                let text = tool.maxPercent.map { "\($0)%" } ?? "-"
                let attrStr = NSAttributedString(string: text, attributes: attrs)
                let strSize = attrStr.size()
                let y = (height - strSize.height) / 2
                attrStr.draw(at: NSPoint(x: x, y: y))
                x += ceil(strSize.width)
                if idx < tools.count - 1 { x += itemGap }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - 시간 포맷터
enum ResetFormatter {
    static func fromAny(_ value: Any?) -> String {
        if let ts = value as? Double { return fromUnix(ts) }
        if let ts = value as? Int { return fromUnix(Double(ts)) }
        if let iso = value as? String { return fromISO(iso) }
        return ""
    }

    static func fromISO(_ iso: String?) -> String {
        guard let iso else { return "" }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        guard let date = f1.date(from: iso) ?? f2.date(from: iso) else { return "" }
        return relativeText(to: date)
    }

    static func fromUnix(_ ts: Double?) -> String {
        guard let ts else { return "" }
        return relativeText(to: Date(timeIntervalSince1970: ts))
    }

    private static func relativeText(to date: Date) -> String {
        let diff = Int(date.timeIntervalSinceNow)
        if diff <= 0 { return "곧 리셋" }
        let days = diff / 86400
        let hours = (diff % 86400) / 3600
        let mins = (diff % 3600) / 60
        if days > 0 { return "\(days)일 \(hours)시간 후 리셋" }
        if hours > 0 { return "\(hours)시간 \(mins)분 후 리셋" }
        return "\(mins)분 후 리셋"
    }
}

// MARK: - API 연동 서비스
enum UsageService {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    // 1. Claude Code - OAuth 토큰이 평문으로 노출되지 않으므로 `claude -p /usage` 출력을 파싱
    //    (모델 호출 없이 로컬에서 응답하므로 토큰 비용 없음)
    static func fetchClaude() async -> ToolUsage {
        var tool = ToolUsage(id: "claude", name: "Claude Code", plan: "Ultra ($200)", iconDomain: "claude.ai", accentColor: .orange, limits: [])
        let candidates = [home.appendingPathComponent(".local/bin/claude").path,
                          "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        guard let bin = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            tool.errorMessage = "claude CLI를 찾을 수 없음"
            return tool
        }
        guard let out = runCommand(bin, ["-p", "/usage"], cwd: IconLoader.cacheDir),
              let text = String(data: out, encoding: .utf8) else {
            tool.errorMessage = "사용량 조회 실패 - claude auth status 확인"
            return tool
        }

        // 예: "Current week (all models): 28% used · resets Dec 11 at 7pm (Asia/Seoul)"
        let regex = try! NSRegularExpression(pattern: #"^Current (.+?): (\d+(?:\.\d+)?)% used(?: · day \d+ of \d+)?(?: · resets (.+?))?(?: \([^)]*\))?$"#,
                                             options: .anchorsMatchLines)
        let ns = text as NSString
        var items: [LimitItem] = []
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: m.range(at: 1))
            let label = name.replacingOccurrences(of: "session", with: "5시간 한도")
                .replacingOccurrences(of: "week (all models)", with: "주간 한도")
                .replacingOccurrences(of: "week", with: "주간")
            let pct = Double(ns.substring(with: m.range(at: 2))) ?? 0
            let reset = m.range(at: 3).location != NSNotFound ? "\(ns.substring(with: m.range(at: 3))) 리셋" : ""
            // "week (Fable)" 같은 모델별 한도는 팝오버에만 표시
            let isModelSpecific = name.hasPrefix("week (") && name != "week (all models)"
            items.append(LimitItem(label: label, percent: pct / 100.0, resetText: reset, inMenuBar: !isModelSpecific))
        }
        if items.isEmpty { tool.errorMessage = "사용량 항목 없음" }
        tool.limits = items
        return tool
    }

    // 2. Codex
    static func fetchCodex() async -> ToolUsage {
        var tool = ToolUsage(id: "codex", name: "Codex", plan: "Pro ($200)", iconDomain: "openai.com", accentColor: .green, limits: [])
        let path = home.appendingPathComponent(".codex/auth.json")
        guard let data = try? Data(contentsOf: path),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            tool.errorMessage = "인증 파일 없음 (~/.codex/auth.json)"
            return tool
        }

        let tokens = json["tokens"] as? [String: Any]
        let accessToken = (tokens?["access_token"] as? String) ?? (json["access_token"] as? String)
        let accountId = tokens?["account_id"] as? String

        guard let token = accessToken else {
            tool.errorMessage = "access_token 없음"
            return tool
        }

        var req = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let accountId { req.setValue(accountId, forHTTPHeaderField: "ChatGPT-Account-Id") }

        do {
            let (respData, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200,
                  let body = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
                  let rl = body["rate_limit"] as? [String: Any] else {
                tool.errorMessage = "API 오류 (HTTP \(status))"
                return tool
            }

            var items: [LimitItem] = []
            if let primary = rl["primary_window"] as? [String: Any], let pct = primary["used_percent"] as? Double {
                let winSec = (primary["limit_window_seconds"] as? Double) ?? 18000
                let label = winSec >= 86400 ? "주간 한도" : "\(Int(winSec / 3600))시간 한도"
                items.append(LimitItem(label: label, percent: pct / 100.0, resetText: ResetFormatter.fromUnix(primary["reset_at"] as? Double)))
            }
            if let secondary = rl["secondary_window"] as? [String: Any], let pct = secondary["used_percent"] as? Double {
                let winSec = (secondary["limit_window_seconds"] as? Double) ?? 604800
                let label = winSec >= 86400 ? "주간 한도" : "\(Int(winSec / 3600))시간 한도"
                items.append(LimitItem(label: label, percent: pct / 100.0, resetText: ResetFormatter.fromUnix(secondary["reset_at"] as? Double)))
            }
            if items.isEmpty { tool.errorMessage = "사용량 항목 없음" }
            tool.limits = items
        } catch {
            tool.errorMessage = "네트워크 오류: \(error.localizedDescription)"
        }
        return tool
    }

    static func runCommand(_ path: String, _ args: [String], cwd: URL? = nil) -> Data? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        if let cwd { proc.currentDirectoryURL = cwd }
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        guard (try? proc.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return proc.terminationStatus == 0 ? data : nil
    }

    // 3. OpenCode Go - 로컬 opencode 서비스가 토큰 갱신까지 처리하므로 CLI를 통해 조회
    static func fetchOpenCode() async -> ToolUsage {
        var tool = ToolUsage(id: "opencode", name: "OpenCode Go", plan: "Plus ($40)", iconDomain: "opencode.ai", accentColor: .blue, limits: [])
        let candidates = ["/opt/homebrew/bin/opencode", "/usr/local/bin/opencode",
                          home.appendingPathComponent(".opencode/bin/opencode").path]
        guard let bin = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            tool.errorMessage = "opencode CLI를 찾을 수 없음"
            return tool
        }
        guard let out = runCommand(bin, ["api", "GET", "/api/experimental/usage/limits"]),
              let body = try? JSONSerialization.jsonObject(with: out) as? [String: Any],
              let go = (body["data"] as? [String: Any])?["go"] as? [String: Any] else {
            tool.errorMessage = "사용량 조회 실패 - opencode auth login 확인"
            return tool
        }

        var items: [LimitItem] = []
        for (key, label) in [("rolling", "5시간 한도"), ("weekly", "주간 한도"), ("monthly", "월간 한도")] {
            if let section = go[key] as? [String: Any], let pct = section["percent"] as? Double {
                let resetMs = (section["resetsAt"] as? Double).map { $0 / 1000 }
                items.append(LimitItem(label: label, percent: pct / 100.0, resetText: ResetFormatter.fromUnix(resetMs)))
            }
        }
        if items.isEmpty { tool.errorMessage = "사용량 항목 없음" }
        tool.limits = items
        return tool
    }
}

// MARK: - 상태 관리
@MainActor
class UsageViewModel: ObservableObject {
    @Published var tools: [ToolUsage] = []
    @Published var icons: [String: NSImage] = [:]
    @Published var lastUpdated: Date = Date()
    @Published var isLoading = false

    private var timer: Timer?

    init() {
        loadIcons()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func loadIcons() {
        Task {
            async let c = IconLoader.fetchIcon(domain: "claude.ai")
            async let x = IconLoader.fetchIcon(domain: "openai.com")
            async let g = IconLoader.fetchIcon(domain: "opencode.ai")
            if let img = await c { icons["claude"] = img }
            if let img = await x { icons["codex"] = img }
            if let img = await g { icons["opencode"] = img }
        }
    }

    var menuBarImage: NSImage {
        IconLoader.renderMenuBarImage(tools: tools, icons: icons)
    }

    func refresh() {
        isLoading = true
        Task {
            async let c = UsageService.fetchClaude()
            async let x = UsageService.fetchCodex()
            async let g = UsageService.fetchOpenCode()
            self.tools = await [c, x, g]
            self.lastUpdated = Date()
            self.isLoading = false
        }
    }
}

// MARK: - 앱 진입점
@main
struct AIUsageBarApp: App {
    @StateObject private var vm = UsageViewModel()
    @StateObject private var updater = Updater()

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverContentView(vm: vm, updater: updater)
        } label: {
            Image(nsImage: vm.menuBarImage)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - 팝오버 UI
struct PopoverContentView: View {
    @ObservedObject var vm: UsageViewModel
    @ObservedObject var updater: Updater

    private var footerText: String {
        switch updater.status {
        case .installing(let v): return "v\(v)로 업데이트 중…"
        case .failed: return "v\(updater.currentVersion) · 업데이트 실패"
        case .idle: return "v\(updater.currentVersion) · 5분마다 자동 갱신"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("AI Usage")
                    .font(.headline)
                Spacer()
                Text(vm.lastUpdated, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button(action: { vm.refresh() }) {
                    Image(systemName: "arrow.clockwise")
                        .rotationEffect(.degrees(vm.isLoading ? 360 : 0))
                        .animation(vm.isLoading ? .linear(duration: 0.6).repeatForever(autoreverses: false) : .default, value: vm.isLoading)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            ForEach(vm.tools) { tool in
                ToolCardView(tool: tool, icon: vm.icons[tool.id])
            }

            Divider()

            HStack {
                Text(footerText)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .help({ if case .failed(let msg) = updater.status { return msg }; return "" }())
                Spacer()
                Button("종료") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
        .padding(14)
        .frame(width: 310)
    }
}

struct ToolCardView: View {
    let tool: ToolUsage
    let icon: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let icon {
                    Image(nsImage: icon)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: 14, height: 14)
                        .foregroundStyle(.primary)
                } else {
                    Circle()
                        .fill(tool.accentColor)
                        .frame(width: 8, height: 8)
                }
                Text(tool.name)
                    .font(.subheadline.bold())
                Spacer()
                Text(tool.plan)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08))
                    .clipShape(Capsule())
            }

            if let err = tool.errorMessage {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(tool.limits) { limit in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(limit.label)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(limit.percent * 100))%")
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(limit.percent >= 0.8 ? .red : .primary)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color.primary.opacity(0.1))
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(limit.percent >= 0.8 ? Color.red : tool.accentColor)
                                    .frame(width: geo.size.width * min(max(limit.percent, 0), 1))
                            }
                        }
                        .frame(height: 6)

                        if !limit.resetText.isEmpty {
                            Text(limit.resetText)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
