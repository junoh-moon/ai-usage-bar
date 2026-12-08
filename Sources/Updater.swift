import AppKit
import Foundation
import Security

// MARK: - 자동 업데이트
// GitHub Releases의 최신 dmg를 받아, 현재 앱과 같은 인증서로 서명됐는지 확인한 뒤
// 앱 번들을 교체하고 재실행한다. 서명 확인은 실행 중인 앱의 designated requirement
// (번들 ID + 고정된 릴리스 인증서)를 그대로 사용하므로 다른 서명의 앱은 설치되지 않는다.
@MainActor
final class Updater: ObservableObject {
    enum Status: Equatable {
        case idle
        case installing(String)
        case failed(String)
    }

    nonisolated static let repo = "junoh-moon/ai-usage-bar"
    static let checkInterval: TimeInterval = 6 * 3600

    @Published private(set) var status: Status = .idle
    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0-dev"
    private var timer: Timer?

    /// 로컬 개발 빌드(0.0.0-dev, ad-hoc 서명)는 업데이트하지 않는다.
    var isEnabled: Bool { !currentVersion.contains("-") }

    init() {
        guard isEnabled else { return }
        Task { await check() }
        timer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check() }
        }
    }

    func check() async {
        if case .installing = status { return }
        do {
            guard let release = try await Self.latestRelease(),
                  Self.isNewer(release.version, than: currentVersion) else { return }
            status = .installing(release.version)
            let target = Bundle.main.bundleURL
            try await Task.detached { try await Self.install(dmgURL: release.dmgURL, over: target) }.value
            try Self.relaunch(target)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    // MARK: 릴리스 조회
    struct Release { let version: String; let dmgURL: URL }

    nonisolated static func latestRelease() async throws -> Release? {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let assets = json["assets"] as? [[String: Any]],
              let urlString = assets.compactMap({ $0["browser_download_url"] as? String })
                  .first(where: { $0.hasSuffix(".dmg") }),
              let url = URL(string: urlString) else { return nil }
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, dmgURL: url)
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: 설치
    struct UpdateError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    nonisolated static func install(dmgURL: URL, over target: URL) async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("AIUsageBar-update-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let (downloaded, resp) = try await URLSession.shared.download(from: dmgURL)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            try? fm.removeItem(at: downloaded)
            throw UpdateError("dmg 다운로드 실패")
        }
        let dmg = work.appendingPathComponent("update.dmg")
        try fm.moveItem(at: downloaded, to: dmg)

        let mount = work.appendingPathComponent("mnt")
        try run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen",
                                     "-mountpoint", mount.path, dmg.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }

        let source = mount.appendingPathComponent(target.lastPathComponent)
        // 같은 볼륨에 먼저 복사한 뒤 서명을 확인하고 교체한다.
        let staged = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent).update")
        try? fm.removeItem(at: staged)
        do {
            try run("/usr/bin/ditto", [source.path, staged.path])
            try verifySignature(staged)
            _ = try fm.replaceItemAt(target, withItemAt: staged)
        } catch {
            try? fm.removeItem(at: staged)
            throw error
        }
    }

    /// 새 앱이 실행 중인 앱의 designated requirement를 만족하는지 확인한다.
    nonisolated static func verifySignature(_ app: URL) throws {
        var selfCode: SecCode?
        var selfStatic: SecStaticCode?
        var requirement: SecRequirement?
        var newCode: SecStaticCode?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let selfCode,
              SecCodeCopyStaticCode(selfCode, [], &selfStatic) == errSecSuccess, let selfStatic,
              SecCodeCopyDesignatedRequirement(selfStatic, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &newCode) == errSecSuccess, let newCode else {
            throw UpdateError("서명 정보를 읽을 수 없음")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(newCode, flags, requirement) == errSecSuccess else {
            throw UpdateError("업데이트 서명이 현재 앱과 다름")
        }
    }

    @discardableResult
    nonisolated static func run(_ path: String, _ args: [String]) throws -> Data {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        try proc.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw UpdateError("\(URL(fileURLWithPath: path).lastPathComponent) 실패 (\(proc.terminationStatus))")
        }
        return data
    }

    /// 현재 프로세스가 끝나면 교체된 앱을 다시 연다.
    static func relaunch(_ app: URL) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", app.path]
        try proc.run()
        NSApplication.shared.terminate(nil)
    }
}
