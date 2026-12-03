import AppKit
import SnowCore
import SwiftUI

@MainActor
final class ReleaseNotesProvider: ObservableObject {
    @Published private(set) var releases: [ReleaseNote]
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?

    private static let cacheKey = "app.snowy.cachedReleaseNotes"
    private static let githubAPIURL = URL(string: "https://api.github.com/repos/soloiaros/snowy-mac/releases?per_page=30")!

    init(initialReleases: [ReleaseNote]? = nil) {
        if let initialReleases {
            self.releases = initialReleases
        } else if let cached = Self.loadCachedReleases(), !cached.isEmpty {
            self.releases = cached
        } else {
            self.releases = ReleaseNote.bundledReleases
        }
    }

    private var lastFetch: Date?

    func fetchLatestReleases() async {
        // GitHub allows few anonymous requests; the panel may open this page often.
        guard !isLoading, lastFetch.map({ Date().timeIntervalSince($0) > 600 }) ?? true else { return }
        lastFetch = Date()
        isLoading = true
        lastError = nil
        defer { isLoading = false }

        do {
            var request = URLRequest(url: Self.githubAPIURL)
            request.timeoutInterval = 10
            request.setValue("Snowy-macOS", forHTTPHeaderField: "User-Agent")
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return
            }

            let decoder = JSONDecoder()
            let rawReleases = try decoder.decode([GitHubRelease].self, from: data)
            let parsed = rawReleases.compactMap { ReleaseNotesParser.parse(release: $0) }
            if !parsed.isEmpty {
                self.releases = parsed
                Self.saveCachedReleases(parsed)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private static func loadCachedReleases() -> [ReleaseNote]? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode([ReleaseNote].self, from: data)
    }

    private static func saveCachedReleases(_ releases: [ReleaseNote]) {
        guard let data = try? JSONEncoder().encode(releases) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey)
    }
}

struct PanelReleaseNotesPage: View {
    @ObservedObject var model: SnowyPanelModel
    @ObservedObject var provider: ReleaseNotesProvider
    @ObservedObject var updater: SnowyUpdater

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.12.1"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelPageHeader(title: "What’s New", back: model.back) {
                if provider.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Checking GitHub")
                }
            }

            if let available = updater.availableVersion {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Snowy \(available) is ready")
                            .font(.system(size: 12, weight: .semibold))
                        Text("You have \(cleanVersion(currentVersion))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(updater.isUpdating ? "Updating…" : "Update") { updater.install() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!updater.canInstall)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(Color.accentColor.opacity(0.13), in: .rect(cornerRadius: 12, style: .continuous))
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(provider.releases) { release in
                        releaseCard(release)
                    }
                }
            }
            .frame(maxHeight: 480)

            Link(destination: URL(string: "https://github.com/soloiaros/snowy-mac/releases")!) {
                HStack(spacing: 3) {
                    Text("All releases on GitHub")
                    Image(systemName: "arrow.up.right")
                }
                .font(.system(size: 11))
            }
        }
        .padding(12)
        .task { await provider.fetchLatestReleases() }
    }

    private func releaseCard(_ release: ReleaseNote) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(release.version.hasPrefix("v") ? release.version : "v\(release.version)")
                    .font(.system(size: 13, weight: .bold))
                if let available = updater.availableVersion, matches(release.version, available) {
                    badge("New", prominent: true)
                } else if matches(release.version, currentVersion) {
                    badge("Installed", prominent: false)
                }
                Spacer()
                if let date = release.publishedAt {
                    Text(date, style: .date)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(release.highlights.enumerated()), id: \.offset) { _, highlight in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "snowflake")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        Text(LocalizedStringKey(highlight))
                            .font(.system(size: 11))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let url = release.htmlURL {
                Link(destination: url) {
                    HStack(spacing: 3) {
                        Text("View on GitHub")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 10, weight: .medium))
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PanelPlatter())
    }

    private func badge(_ text: String, prominent: Bool) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(prominent ? Color.accentColor : Color.secondary.opacity(0.2), in: Capsule())
            .foregroundStyle(prominent ? Color.white : Color.secondary)
    }

    private func cleanVersion(_ version: String) -> String {
        version.hasPrefix("v") || version.hasPrefix("V") ? String(version.dropFirst()) : version
    }

    private func matches(_ a: String, _ b: String) -> Bool {
        cleanVersion(a) == cleanVersion(b)
    }
}
