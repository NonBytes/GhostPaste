import AppKit
import SwiftUI
import Foundation
import Observation

struct AppUpdateInfo: Equatable, Sendable {
    let version: String
    let url: URL
}

@MainActor @Observable final class UpdateChecker {
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/NonBytes/RedactLens/releases/latest")!
    static let releasesPageURL = URL(string: "https://github.com/NonBytes/RedactLens/releases/latest")!

    private(set) var availableUpdate: AppUpdateInfo?
    private(set) var checking = false
    var dismissed = false

    static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    }

    private static func strippingLeadingV(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "v" || $0 == "V" })
    }

    static func normalizedVersion(_ raw: String) -> [Int] {
        let trimmed = strippingLeadingV(raw)
        let core = trimmed.split(separator: "-", maxSplits: 1).first ?? Substring(trimmed)
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }

    static func isNewer(_ remote: String, than current: String) -> Bool {
        let r = normalizedVersion(remote)
        let c = normalizedVersion(current)
        let count = max(r.count, c.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let cv = i < c.count ? c[i] : 0
            if rv != cv { return rv > cv }
        }
        return false
    }

    struct ReleasePayload: Decodable {
        let tag_name: String
        let html_url: String
        let draft: Bool?
        let prerelease: Bool?
    }

    static func parseUpdate(from data: Data, currentVersion: String = currentVersion) -> AppUpdateInfo? {
        guard let payload = try? JSONDecoder().decode(ReleasePayload.self, from: data),
              payload.draft != true,
              payload.prerelease != true,
              isNewer(payload.tag_name, than: currentVersion),
              let url = URL(string: payload.html_url) else {
            return nil
        }
        let version = strippingLeadingV(payload.tag_name)
        return AppUpdateInfo(version: version, url: url)
    }

    func checkInBackground() async {
        guard !checking else { return }
        _ = await fetchLatest(interactive: false)
    }

    func checkInteractively() async {
        guard !checking else { return }
        let outcome = await fetchLatest(interactive: true)
        switch outcome {
        case .update(let info):
            if presentDialog(
                title: "GhostPaste \(info.version) is available",
                message: "You are currently using version \(Self.currentVersion).\nDownload the latest release from GitHub.",
                primaryTitle: "Open GitHub Release",
                secondaryTitle: "Later"
            ) {
                NSWorkspace.shared.open(info.url)
            }
        case .upToDate:
            presentDialog(
                title: "You're up to date",
                message: "GhostPaste \(Self.currentVersion) is the latest version.",
                primaryTitle: "OK",
                secondaryTitle: nil
            )
        case .failed:
            if presentDialog(
                title: "Could not check for updates",
                message: "Check your internet connection or open the GitHub Releases page directly.",
                primaryTitle: "Open GitHub Releases",
                secondaryTitle: "Close"
            ) {
                NSWorkspace.shared.open(Self.releasesPageURL)
            }
        }
    }

    @discardableResult
    private func presentDialog(title: String, message: String, primaryTitle: String, secondaryTitle: String?) -> Bool {
        var accepted = false
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Software Update"
        window.isReleasedWhenClosed = false
        let view = UpdateDialogView(
            title: title,
            message: message,
            primaryTitle: primaryTitle,
            secondaryTitle: secondaryTitle,
            onPrimary: {
                accepted = true
                NSApp.stopModal()
                window.close()
            },
            onSecondary: {
                NSApp.stopModal()
                window.close()
            }
        )
        window.contentViewController = NSHostingController(rootView: view.preferredColorScheme(.light))
        window.center()
        NSApp.runModal(for: window)
        return accepted
    }

    private enum FetchOutcome {
        case update(AppUpdateInfo)
        case upToDate
        case failed
    }

    private func fetchLatest(interactive: Bool) async -> FetchOutcome {
        checking = true
        defer { checking = false }
        var request = URLRequest(url: Self.latestReleaseAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return .failed
            }
            if let update = Self.parseUpdate(from: data) {
                availableUpdate = update
                if interactive { dismissed = false }
                return .update(update)
            }
            availableUpdate = nil
            return .upToDate
        } catch {
            return .failed
        }
    }
}

private struct UpdateDialogView: View {
    let title: String
    let message: String
    let primaryTitle: String
    let secondaryTitle: String?
    let onPrimary: () -> Void
    let onSecondary: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: Brand.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
            VStack(spacing: 6) {
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                if let secondaryTitle {
                    Button(secondaryTitle, action: onSecondary)
                        .buttonStyle(ActionButtonStyle())
                        .keyboardShortcut(.cancelAction)
                }
                Button(primaryTitle, action: onPrimary)
                    .buttonStyle(ActionButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 340)
        .background(Theme.background)
    }
}
