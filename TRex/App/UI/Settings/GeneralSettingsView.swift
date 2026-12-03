import SwiftUI
import TRexCore
import CryptoKit

struct GeneralSettingsView: View {
    @EnvironmentObject var preferences: Preferences
    @EnvironmentObject var appDelegate: AppDelegate
    @ObservedObject private var launchAtLogin = LaunchAtLogin.observable
    @State private var visionLanguages: [LanguageManager.Language] = []
    @State private var showHideIconAlert = false
    let width: CGFloat = 90
    
    var body: some View {
        Form {
            HStack {
                HStack {
                    Spacer()
                    Text("OCR Engine:")
                }.frame(width: width)
                VStack(alignment: .leading, spacing: 2) {
                    Text(activeEngineTitle)
                    Text(activeEngineDetail)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }

            ToggleView(label: "Startup", secondLabel: "Start at Login",
                       state: $launchAtLogin.isEnabled,
                       width: width)

            ToggleView(label: "Sounds",
                       secondLabel: "Play Sounds",
                       state: $preferences.captureSound,
                       width: width)
            ToggleView(label: "Capture",
                       secondLabel: "Freeze screen during selection",
                       state: $preferences.freezeScreenDuringSelection,
                       width: width)
            ToggleView(label: "Notifications",
                       secondLabel: "Show Recognized Text",
                       state: $preferences.resultNotification,
                       width: width)
            ToggleView(label: "Menu Bar", secondLabel: "Show Icon",
                       state: Binding(
                           get: { preferences.showMenuBarIcon },
                           set: { newValue in
                               if newValue {
                                   preferences.showMenuBarIcon = true
                               } else {
                                   showHideIconAlert = true
                               }
                           }
                       ),
                       width: width)
            .alert("Hide Menu Bar Icon?", isPresented: $showHideIconAlert) {
                Button("Hide Icon") {
                    preferences.showMenuBarIcon = false
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You can reopen settings by launching TRex again, or by running \"open trex://showPreferences\" in Terminal.")
            }

            if preferences.showMenuBarIcon {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .foregroundColor(Color(NSColor.controlBackgroundColor))
                    HStack {
                        ForEach(Preferences.MenuBarIcon.allCases, id: \.self) { item in
                            Button {
                                preferences.menuBarIcon = item
                            } label: {
                                MenuBarIconView(item: item, selected: $preferences.menuBarIcon)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Menu bar icon \(item.rawValue)")
                            .accessibilityAddTraits(preferences.menuBarIcon == item ? .isSelected : [])
                        }
                    }
                }.frame(height: 70)
                    .padding([.leading, .trailing], 10)
            }

            // Only show Recognition Language section when using Apple Vision (not Tesseract)
            if !preferences.tesseractEnabled {
                Section(header: Text("Recognition Language")) {
                    if #available(OSX 13.0, *) {
                        HStack {
                            ToggleView(label: "", secondLabel: "Automatic",
                                       state: $preferences.automaticLanguageDetection,
                                       width: 0)
                            Picker(selection: $preferences.recognitionLanguageCode, label: Text("")) {
                                ForEach(visionLanguages, id: \.code) { language in
                                    Text(language.displayNameWithFlag)
                                        .tag(language.code)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .disabled(preferences.automaticLanguageDetection)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color(NSColor.separatorColor.withAlphaComponent(0.3)), lineWidth: 0.5)
                            )
                            Spacer()
                        }
                    } else {
                        Picker(selection: $preferences.recognitionLanguageCode, label: Text("")) {
                            ForEach(visionLanguages, id: \.code) { language in
                                Text(language.displayNameWithFlag)
                                    .tag(language.code)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .labelsHidden()
                        .disabled(preferences.automaticLanguageDetection)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(NSColor.separatorColor.withAlphaComponent(0.3)), lineWidth: 0.5)
                        )
                    }
                    Text("More languages are available in the Tesseract menu")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.top, 4)

                    if llmOCREnabled {
                        // Language settings only survive in the Vision fallback path once
                        // LLM OCR owns the capture.
                        Text(llmFallbackEnabled
                             ? "LLM OCR recognizes every language. These settings apply to the Apple Vision fallback only."
                             : "LLM OCR recognizes every language and has no Apple Vision fallback, so these settings are not used.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .disabled(llmOCREnabled && !llmFallbackEnabled)
            } else {
                // When Tesseract is enabled, show a note about language configuration
                Section(header: Text("Language Settings")) {
                    Text("Language configuration is available in the Tesseract settings tab")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()

            #if !MAC_APP_STORE
            Divider()

            // CLI Installation
            Section(header: Text("Command Line Tool")) {
                CLIInstallRow()
            }

            Divider()
            Section(header: Text("Updates")) {
                HStack {
                    Button("Check for Updates", action: {
                        checkForUpdates()
                    })
                    Spacer()
                    Toggle("Include beta updates", isOn: $preferences.includeBetaUpdates)
                        .toggleStyle(.checkbox)
                }
            }
            #endif
        }
        .padding(20)
        .frame(width: 500, height: settingsHeight)
        .onAppear {
            loadVisionLanguages()
        }
    }
    
    private var llmOCREnabled: Bool {
        preferences.llmEnabled && preferences.llmEnableOCR
    }

    private var llmFallbackEnabled: Bool {
        preferences.llmFallbackToBuiltIn
    }

    /// The engine follows the Tesseract and LLM toggles rather than being picked
    /// directly, so show the result instead of leaving users to infer it.
    private var activeEngine: ActiveOCREngine {
        TRex.activeOCREngine(
            tesseractEnabled: preferences.tesseractEnabled,
            tesseractLanguagesConfigured: !preferences.tesseractLanguages.isEmpty,
            llmOCRConfigured: llmOCREnabled,
            automaticLanguageDetection: preferences.automaticLanguageDetection
        )
    }

    private var activeEngineTitle: String {
        switch activeEngine {
        case .appleVision:
            return "Apple Vision (built-in)"
        case .tesseract:
            return "Tesseract OCR"
        case .llm:
            return "LLM OCR (\(preferences.llmOCRProvider))"
        }
    }

    private var activeEngineDetail: String {
        switch activeEngine {
        case .appleVision:
            return preferences.automaticLanguageDetection
                ? "On-device recognition with automatic language detection."
                : "On-device recognition of the selected language, no setup required."
        case .tesseract:
            return "Tesseract handles every capture while it is enabled. Configure its languages in the Tesseract tab."
        case .llm:
            return preferences.llmFallbackToBuiltIn
                ? "Captures go to the language model; Apple Vision is the fallback if it fails or times out."
                : "Captures go to the language model, with no Apple Vision fallback; a failed capture is reported."
        }
    }

    /// Height varies based on visible sections:
    /// - The active-engine row adds ~40pt.
    /// - Tesseract enabled hides the language picker section, reducing height by ~60pt.
    /// - Menu bar icon shown adds the icon grid row (~80pt).
    /// - Non-MAS builds add CLI install + updates sections (~80pt).
    private var settingsHeight: CGFloat {
        var height: CGFloat = 280
        if !preferences.tesseractEnabled {
            height += 60
        }
        if !preferences.tesseractEnabled, llmOCREnabled {
            // Extra caption explaining that language settings only affect the fallback.
            height += 24
        }
        if preferences.showMenuBarIcon {
            height += 80
        }
        #if !MAC_APP_STORE
        height += 80
        #endif
        return height
    }

    private func loadVisionLanguages() {
        let manager = LanguageManager.shared
        let allLanguages = manager.availableLanguages()
        // Filter to only Vision-supported languages
        visionLanguages = allLanguages
            .filter { $0.source == .vision || $0.source == .both }
            .sorted { $0.displayName < $1.displayName }
    }
    
    #if !MAC_APP_STORE
    func checkForUpdates() {
        guard let updater = appDelegate.softwareUpdater else {
            return
        }
        updater.checkForUpdates()
    }
    #endif
}

struct MenuBarIconView: View {
    let item: Preferences.MenuBarIcon
    @Binding var selected: Preferences.MenuBarIcon
    var isSelected: Bool {
        selected == item
    }

    var body: some View {
        VStack(spacing: 2) {
            item.image()
                .resizable()
                .accentColor(isSelected ? .blue : .white)
                .frame(width: 30, height: 30, alignment: .center)
                .padding(3)
                .border(isSelected ? Color.blue : Color.clear, width: 2)
            Circle()
                .fill(isSelected ? Color.blue : Color.gray)
                .frame(width: 8, height: 8)
                .padding([.top], 5)
        }
    }
}

struct ToggleView: View {
    let label: String
    let secondLabel: String
    @Binding var state: Bool
    let width: CGFloat

    var mainLabel: String {
        guard !label.isEmpty else { return "" }
        return "\(label):"
    }

    var body: some View {
        HStack {
            HStack {
                Spacer()
                Text(mainLabel)
            }.frame(width: width)
            Toggle("", isOn: $state)
            Text(secondLabel)
            Spacer()
        }
    }
}

struct CLIInstallRow: View {
    @State private var isCLIInstalled = false
    @State private var isDownloading = false
    @State private var downloadProgress: Double = 0
    @State private var errorMessage: String?

    // Install to user's local bin directory (no admin required)
    private let installPath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/bin/trex")
        .path

    var body: some View {
        HStack {
            if isDownloading {
                ProgressView(value: downloadProgress, total: 1.0)
                    .frame(width: 80)
                Text("\(Int(downloadProgress * 100))%")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else if isCLIInstalled {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("TRex CLI installed")
                        .font(.body)
                    Text(installPath)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else {
                Button("Install TRex CLI") {
                    installCLI()
                }
            }

            Spacer()

            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
                    .lineLimit(1)
            }
        }
        .onAppear {
            checkCLIInstallation()
        }
    }

    private func checkCLIInstallation() {
        isCLIInstalled = FileManager.default.fileExists(atPath: installPath)
    }

    private func installCLI() {
        isDownloading = true
        errorMessage = nil
        downloadProgress = 0

        Task {
            do {
                try await downloadAndInstallCLI()
                await MainActor.run {
                    isCLIInstalled = true
                    isDownloading = false
                }
            } catch {
                // Log full error to console for debugging
                print("CLI Installation Error: \(error)")
                if let localizedError = error as? LocalizedError {
                    print("Error Description: \(localizedError.errorDescription ?? "None")")
                    print("Failure Reason: \(localizedError.failureReason ?? "None")")
                    print("Recovery Suggestion: \(localizedError.recoverySuggestion ?? "None")")
                }

                await MainActor.run {
                    errorMessage = "Failed: \(error.localizedDescription)"
                    isDownloading = false
                }
            }
        }
    }

    private func findReleaseWithCLI() async throws -> GitHubRelease {
        // Get current app version
        guard let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            throw CLIInstallError.cannotDetermineAppVersion
        }

        // Fetch all releases to find matching version
        guard let allReleasesURL = URL(string: "https://api.github.com/repos/amebalabs/TRex/releases") else {
            throw CLIInstallError.invalidDownloadURL
        }
        let allData = try await downloadData(from: allReleasesURL)
        let allReleases = try JSONDecoder().decode([GitHubRelease].self, from: allData)

        // Find release matching current app version
        guard let matchingRelease = allReleases.first(where: { release in
            // Tag format is v1.8.0 or v1.9.1-BETA-2
            let tag = release.tagName
            // Strip 'v' prefix and compare
            let versionString = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            return versionString == appVersion
        }) else {
            throw CLIInstallError.noMatchingRelease(version: appVersion)
        }

        // Verify the release has CLI assets
        guard matchingRelease.assets.contains(where: { $0.name == "trex" }) else {
            throw CLIInstallError.noCliInRelease(version: appVersion)
        }

        return matchingRelease
    }

    private func downloadAndInstallCLI() async throws {
        // Find appropriate release with CLI assets
        let release = try await findReleaseWithCLI()

        // Find CLI asset and checksum
        guard let cliAsset = release.assets.first(where: { $0.name == "trex" }) else {
            throw CLIInstallError.assetNotFound
        }

        guard let checksumAsset = release.assets.first(where: { $0.name == "trex.sha256" }) else {
            throw CLIInstallError.checksumNotFound
        }

        await MainActor.run { downloadProgress = 0.2 }

        // Download checksum file
        guard let checksumURL = URL(string: checksumAsset.browserDownloadURL),
              let binaryURL = URL(string: cliAsset.browserDownloadURL) else {
            throw CLIInstallError.invalidDownloadURL
        }

        let checksumData = try await downloadData(from: checksumURL)
        let checksumString = String(data: checksumData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let expectedChecksum = checksumString.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""

        guard expectedChecksum.count == 64,
              expectedChecksum.allSatisfy(\.isHexDigit) else {
            throw CLIInstallError.invalidChecksum
        }

        await MainActor.run { downloadProgress = 0.4 }

        // Download CLI binary
        let binaryData = try await downloadData(from: binaryURL)

        await MainActor.run { downloadProgress = 0.6 }

        // Verify checksum
        let computedChecksum = SHA256.hash(data: binaryData)
        let computedChecksumString = computedChecksum.compactMap { String(format: "%02x", $0) }.joined()

        guard computedChecksumString.caseInsensitiveCompare(expectedChecksum) == .orderedSame else {
            throw CLIInstallError.checksumMismatch
        }

        await MainActor.run { downloadProgress = 0.8 }

        // Create ~/.local/bin directory if it doesn't exist
        let installURL = URL(fileURLWithPath: installPath)
        let binDir = installURL.deletingLastPathComponent()
        let stagedURL = binDir.appendingPathComponent(".trex-\(UUID().uuidString).tmp")

        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true, attributes: nil)
        defer { try? FileManager.default.removeItem(at: stagedURL) }

        // Stage and permission the replacement in the destination directory so
        // replacing an existing CLI is atomic and never leaves a partial binary.
        try binaryData.write(to: stagedURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stagedURL.path)

        if FileManager.default.fileExists(atPath: installPath) {
            _ = try FileManager.default.replaceItemAt(installURL, withItemAt: stagedURL)
        } else {
            try FileManager.default.moveItem(at: stagedURL, to: installURL)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installPath)

        // Verify installation succeeded
        guard FileManager.default.fileExists(atPath: installPath) else {
            throw CLIInstallError.installationFailed("Installation did not complete")
        }

        await MainActor.run { downloadProgress = 1.0 }
    }

    private func downloadData(from url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw CLIInstallError.httpError((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return data
    }
}

enum CLIInstallError: LocalizedError {
    case assetNotFound
    case checksumNotFound
    case invalidChecksum
    case checksumMismatch
    case installationFailed(String)
    case cannotDetermineAppVersion
    case noMatchingRelease(version: String)
    case noCliInRelease(version: String)
    case userCancelled
    case invalidDownloadURL
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .assetNotFound:
            return "CLI binary not found in release"
        case .checksumNotFound:
            return "Checksum file not found in release"
        case .invalidChecksum:
            return "Invalid checksum format"
        case .checksumMismatch:
            return "Security verification failed: Binary checksum mismatch"
        case .installationFailed(let details):
            return "Installation failed: \(details)"
        case .cannotDetermineAppVersion:
            return "Cannot determine app version"
        case .noMatchingRelease(let version):
            return "No release found for version \(version)"
        case .noCliInRelease(let version):
            return "Version \(version) doesn't include CLI. Please check for app updates."
        case .userCancelled:
            return "Installation cancelled by user"
        case .invalidDownloadURL:
            return "Release contains an invalid download URL"
        case .httpError(let statusCode):
            return "Download failed with HTTP status \(statusCode)"
        }
    }
}

struct GitHubRelease: Decodable {
    let tagName: String
    let assets: [GitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case assets
    }
}

struct GitHubAsset: Decodable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}
