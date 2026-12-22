//
//  SettingsView.swift
//  Media Organizer
//

import SwiftUI
import AppKit
import FoundationModels

/// Apple Intelligence's purple, pink, orange and blue sweep, used on its SF Symbol.
enum AppleIntelligenceStyle {
    static let gradient = LinearGradient(
        colors: [
            Color(red: 0.36, green: 0.55, blue: 1.0),
            Color(red: 0.62, green: 0.38, blue: 0.98),
            Color(red: 0.96, green: 0.36, blue: 0.62),
            Color(red: 1.0, green: 0.62, blue: 0.30)
        ],
        startPoint: .bottomLeading,
        endPoint: .topTrailing
    )
}

/// The app's glass surface is the system's own Liquid Glass. It follows System Settings > Appearance
/// (Clear or Tinted) and Reduce Transparency by itself, so the app has no glass settings to get wrong.
struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    var interactive = false
    var highlight = false

    func body(content: Content) -> some View {
        let glass: Glass = highlight ? .regular.tint(Color.accentColor.opacity(0.35)) : .regular
        content.glassEffect(interactive ? glass.interactive() : glass, in: shape)
    }
}

extension View {
    func glassSurface<S: Shape>(_ shape: S, interactive: Bool = false, highlight: Bool = false) -> some View {
        modifier(GlassSurface(shape: shape, interactive: interactive, highlight: highlight))
    }
}

struct MediaOrganizerSettingsView: View {
    @AppStorage("engine") private var engineRaw = LLMEngineType.appleIntelligence.rawValue
    @AppStorage("cloudProvider") private var providerRaw = CloudProvider.openAI.rawValue
    @AppStorage("ollamaURL") private var ollamaURL = "http://localhost:11434"
    @AppStorage("lmStudioURL") private var lmStudioURL = "http://localhost:1234"
    @AppStorage("customCloudURL") private var customCloudURL = ""
    @AppStorage("backgroundStyle") private var backgroundStyle = "aurora"
    @AppStorage("namingTemplate") private var namingTemplate: String = "Descriptive Name"
    @AppStorage("customInstructions") private var customInstructions: String = ""
    
    // Organization Preferences
    @AppStorage("createSubfolders") private var createSubfolders: Bool = false
    @AppStorage("applyFinderTags") private var applyFinderTags: Bool = true
    
    // Casual Settings
    @AppStorage("enableSounds") private var enableSounds: Bool = true
    @AppStorage("enableNotifications") private var enableNotifications: Bool = true
    @AppStorage("completionSound") private var completionSound: String = CompletionAlert.defaultSound
    @AppStorage(DockPhotoIcon.enabledKey) private var dockPhotoFollowsDay: Bool = true
    @State private var testNoteMessage: String?
    @AppStorage("defaultCategory") private var defaultCategory: String = "Organized"
    
    // Engine picker state (the chosen model is saved per engine, the API key in the Keychain)
    @State private var models: [String] = []
    @State private var selectedModel = ""
    @State private var apiKey = ""
    @State private var isLoadingModels = false
    @State private var isTesting = false
    @State private var selectionToken = 0
    @State private var keyEditToken = 0
    @State private var engineNote: (text: String, ok: Bool)?

    @Environment(\.colorScheme) var colorScheme
    
    @State private var isCheckingForUpdates = false
    @State private var updateMessage: String? = nil
    @State private var latestVersion: String? = nil
    @State private var releaseNotes: String? = nil
    @State private var latestDownloadURL: URL?
    /// The release's GitHub page, used when a release has no DMG to download.
    @State private var latestReleasePage: URL?
    
    @State private var isDownloading = false
    @State private var downloadProgress: Double = 0
    @State private var downloadURL: URL? = nil
    
    private let currentVersion = AppInfo.version
    
    var body: some View {
        TabView {
            generalTab
                .frame(height: 600)
                .tabItem { Label("General", systemImage: "gearshape") }
            engineTab
                .frame(height: 600)
                .tabItem { Label("AI Engine", systemImage: "cpu") }
            updatesTab
                .frame(height: 280)
                .tabItem { Label("Updates", systemImage: "arrow.clockwise.circle") }
        }
        .frame(width: 550)
        .background(VisualEffectView().ignoresSafeArea())
    }
    
    var generalTab: some View {
        ScrollView {
            VStack(spacing: 18) {
                settingsCard(title: "Files", icon: "folder") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Placement:", selection: $createSubfolders) {
                            Text("Keep in current folder").tag(false)
                            Text("Sort into category folders").tag(true)
                        }
                        .pickerStyle(.radioGroup)
                        caption(createSubfolders ? "Makes folders like Photos or Documents next to your files." : "Files stay where they are and only get new names.")

                        Toggle("Add Finder tags for Spotlight search", isOn: $applyFinderTags)
                            .padding(.top, 4)

                        HStack {
                            Text("Fallback category:")
                            TextField("Organized", text: $defaultCategory)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 150)
                        }
                        caption("Used when a file can't be analyzed.")
                    }
                }

                settingsCard(title: "Naming", icon: "textformat") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Rule:", selection: $namingTemplate) {
                            Text("Descriptive (Default)").tag("Descriptive Name")
                            Text("Concise (Short, max 40 chars)").tag("Concise — strict max 40 chars, drop context segment, keep only Subject - Detail")
                            Text("With Date Prefix").tag("YYYY-MM-DD - Descriptive Name")
                            Text("Category Prefix").tag("Category - Descriptive Name")
                            Text("SEO-Friendly (lowercase-hyphens)").tag("SEO — all lowercase, words separated by hyphens, no spaces, ideal for web uploads")
                            Text("Music-Focused (Artist - Title)").tag("Music — for music files use 'Artist - Title - Album'. For other files, normal descriptive naming.")
                        }
                        .pickerStyle(.menu)
                        caption(namingRuleCaption)

                        DisclosureGroup("Special instructions for the AI") {
                            VStack(alignment: .leading, spacing: 6) {
                                caption("For example \"Put the client name first\". Keyword naming ignores this.")
                                TextEditor(text: $customInstructions)
                                    .scrollContentBackground(.hidden)
                                    .frame(height: 70)
                                    .padding(6)
                                    .background(Color.primary.opacity(0.05))
                                    .cornerRadius(8)
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                            }
                            .padding(.top, 6)
                        }
                    }
                }

                settingsCard(title: "When Finished", icon: "bell") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Toggle("Play a sound", isOn: $enableSounds)
                            Spacer()
                            Picker("Sound", selection: $completionSound) {
                                ForEach(CompletionAlert.sounds, id: \.self) { Text($0).tag($0) }
                            }
                            .labelsHidden()
                            .frame(width: 130)
                            .onChange(of: completionSound) { _, new in CompletionAlert.play(new) }
                            .disabled(!enableSounds)
                            Button("Play") { CompletionAlert.play(completionSound) }
                                .disabled(!enableSounds)
                        }
                                        HStack {
                            Toggle("Show a notification", isOn: $enableNotifications)
                            Spacer()
                            Button("Send Test") {
                                CompletionAlert.postNotification(body: "This is how a finished batch will look.") { ok in
                                    Task { @MainActor in
                                        testNoteMessage = ok ? nil : "Notifications are off for this app. Turn them on in System Settings, Notifications."
                                    }
                                }
                            }
                            .disabled(!enableNotifications)
                        }
                        if let testNoteMessage { caption(testNoteMessage) }
                    }
                }

                settingsCard(title: "Appearance", icon: "circle.lefthalf.filled") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Background:", selection: $backgroundStyle) {
                            Text("Aurora: drifting colors").tag("aurora")
                            Text("Glow: soft and still").tag("glow")
                            Text("Solid: plain and quiet").tag("solid")
                        }
                        .pickerStyle(.radioGroup)
                        caption("Aurora holds still when Reduce Motion is on or the window is in the background.")

                        Toggle("Dock icon photo follows the time of day", isOn: $dockPhotoFollowsDay)
                            .onChange(of: dockPhotoFollowsDay) { DockPhotoIcon.refresh() }
                            .padding(.top, 4)
                        caption("Sunrise to night, worked out on this Mac from your time zone. No location access.")
                    }
                }

            }
            .padding(20)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var namingRuleCaption: String {
        if namingTemplate.hasPrefix("Descriptive") || namingTemplate.hasPrefix("Music") {
            return "The AI follows this as a guide."
        }
        return "Always applied, whatever the AI suggests."
    }

    /// Version and updates on one card, with the button beside the version instead of at the window's foot.
    /// The update logic itself is unchanged.
    var updatesTab: some View {
        ScrollView {
            settingsCard(title: "Updates", icon: "arrow.clockwise.circle") { aboutRow }
                .padding(20)
        }
    }

    private var aboutRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon).resizable().frame(width: 56, height: 56)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Media Organizer").font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 6) {
                        Text("Version \(currentVersion)").font(.system(size: 12)).foregroundStyle(.secondary)
                        Text("ALPHA")
                            .font(.system(size: 9, weight: .black))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange, in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(.white)
                            .accessibilityLabel("Alpha version")
                    }
                }
                Spacer()
                if let version = latestVersion {
                    Button(action: { downloadAndInstall(version: version) }) {
                        if latestDownloadURL == nil {
                            Label("View v\(version) on GitHub", systemImage: "arrow.up.right.square")
                        } else {
                            Label("Download v\(version)", systemImage: "arrow.down.circle")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isDownloading || (latestDownloadURL == nil && latestReleasePage == nil))
                } else {
                    Button(action: checkForUpdates) {
                        if isCheckingForUpdates { ProgressView().controlSize(.small) } else { Text("Check for Updates") }
                    }
                    .disabled(isCheckingForUpdates)
                }
            }
            if let message = updateMessage {
                caption(message)
            }
            if let notes = releaseNotes, latestVersion != nil {
                caption(notes).lineLimit(4)
            }
            Divider().padding(.vertical, 2)
            HStack {
                caption("Something not working? Reports go to the project's GitHub page.")
                Spacer()
                Button("Report a Problem…") { NSWorkspace.shared.open(AppInfo.reportProblemURL) }
                    .help("Opens a new GitHub issue with the app and macOS versions filled in. GitHub sees those when the page opens; the issue is posted only when you submit it.")
            }
            if isDownloading {
                ProgressView().progressViewStyle(.linear)
            }
        }
    }

    // MARK: - AI Engine tab

    private var engine: LLMEngineType { LLMEngineType(rawValue: engineRaw) ?? .appleIntelligence }
    private var provider: CloudProvider { CloudProvider(rawValue: providerRaw) ?? .openAI }

    var engineTab: some View {
        ScrollView {
            VStack(spacing: 25) {
                settingsCard(title: "AI Engine", icon: "cpu") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Engine:", selection: $engineRaw) {
                            ForEach(LLMEngineType.allCases, id: \.rawValue) { option in
                                Text("\(option.displayName)  ·  \(option.summary)").tag(option.rawValue)
                            }
                        }
                        .pickerStyle(.radioGroup)
                    }
                }

                switch engine {
                case .appleIntelligence: appleCard
                case .ollama, .lmStudio: localCard
                case .cloud: cloudCard
                }

                privacyCard
            }
            .padding(20)
        }
        .onAppear { loadEngineSelection() }
        .onChange(of: engineRaw) { loadEngineSelection() }
        .onChange(of: providerRaw) { loadEngineSelection() }
        .onChange(of: selectedModel) { saveSelectedModel() }
    }

    /// Writes to the Keychain only when you type or paste, never when the tab loads or switches provider.
    private var apiKeyBinding: Binding<String> {
        Binding(
            get: { apiKey },
            set: { newValue in
                apiKey = newValue
                if !KeychainStore.write(newValue, account: EngineSettings.keychainAccount(for: provider)) {
                    engineNote = ("The Keychain wouldn't save this key, so it will be lost when you quit.", false)
                }
                // Load the model list a moment after typing or pasting stops, so you never have to press Return.
                keyEditToken += 1
                let edit = keyEditToken
                if !newValue.isEmpty {
                    Task {
                        try? await Task.sleep(for: .milliseconds(900))
                        if edit == keyEditToken { await refreshModels() }
                    }
                }
            }
        )
    }

    private var appleCard: some View {
        settingsCard(title: "Apple Intelligence", icon: "laptopcomputer") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    Image(systemName: "apple.intelligence")
                        .font(.system(size: 44))
                        .foregroundStyle(AppleIntelligenceStyle.gradient)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("The model built into your Mac")
                            .font(.headline)
                        Label(appleStatusText, systemImage: appleIsReady ? "checkmark.circle.fill" : "info.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(appleIsReady ? Color.green : Color.orange)
                    }
                }
                Text("If it can't answer, the file is named from keywords instead, and review marks it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Data and privacy

    private func privacyLine(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .frame(width: 18)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var privacyCard: some View {
        settingsCard(title: "Data and privacy", icon: "hand.raised") {
            VStack(alignment: .leading, spacing: 10) {
                switch engine {
                case .appleIntelligence:
                    privacyLine("lock.fill", "Nothing leaves your Mac. Names, text and scene labels stay on this device.")
                    privacyLine("wifi.slash", "Works offline, with no account, key or cost.")
                case .ollama, .lmStudio:
                    let local = EngineSettings.isLoopback(engine == .ollama ? ollamaURL : lmStudioURL)
                    if local {
                        privacyLine("lock.fill", "Nothing leaves your Mac. The text goes only to \(engine.displayName) running on this machine.")
                        privacyLine("externaldrive", "The model files live on your disk. Your server's own settings decide whether it keeps logs.")
                    } else {
                        privacyLine("network", "This server is not on your Mac. A short text excerpt of each file is sent over your network to it.")
                        privacyLine("exclamationmark.shield", "Only use a server you control. Anything that can read its traffic or logs can read that text.")
                    }
                    privacyLine("doc.text", "Only text is sent: the file name, words found inside the file, scene labels and basic metadata. Photos, videos and audio are never uploaded.")
                    privacyLine("person.crop.circle.badge.xmark", "No account, no API key, no usage cost.")
                case .cloud:
                    privacyLine("cloud", "A short text excerpt of each file is sent to \(provider.displayName), under your own account. Their privacy policy decides how long they keep it and whether it trains a model.")
                    privacyLine("doc.text", "Only text is sent: the file name, words found inside the file, scene labels and basic metadata. Photos, videos and audio are never uploaded.")
                    privacyLine("key.fill", "Your API key is kept in your Keychain, never in a file or in the app's settings, and is hidden from logs.")
                    privacyLine("dollarsign.circle", "Each file is one small request with a capped reply, billed by \(provider.displayName) to your account. Listing models is free.")
                }
                Divider()
                privacyLine("eye.slash", "No analytics, no tracking, no app account. Apart from the engine above, the app only goes online when you press Check for Updates. Report a Problem opens a GitHub page, and nothing is posted unless you submit it.")
            }
        }
    }

    private var appleIsReady: Bool {
        SystemLanguageModel.default.availability == .available
    }

    private var appleStatusText: String {
        switch SystemLanguageModel.default.availability {
        case .available: return "Apple Intelligence is ready."
        case .unavailable(let reason): return "Apple Intelligence isn't available (\(reason))."
        }
    }

    private var localCard: some View {
        settingsCard(title: engine.displayName, icon: "desktopcomputer") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Server:")
                    TextField("Address", text: engine == .ollama ? $ollamaURL : $lmStudioURL)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await refreshModels() } }
                }
                modelRow
                testRow
                if EngineSettings.isLoopback(engine == .ollama ? ollamaURL : lmStudioURL) {
                    Label("Runs on your Mac. Nothing leaves it.", systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Label("This server isn't on your Mac. A short text excerpt of each file is sent to it.", systemImage: "exclamationmark.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var cloudCard: some View {
        settingsCard(title: "Cloud", icon: "cloud") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Provider:", selection: $providerRaw) {
                    ForEach(CloudProvider.menuGroups, id: \.title) { group in
                        Section(group.title) {
                            ForEach(group.providers, id: \.rawValue) { Text($0.displayName).tag($0.rawValue) }
                        }
                    }
                }
                .pickerStyle(.menu)

                if provider == .custom {
                    HStack {
                        Text("Address:")
                        TextField("https://your-server.example/v1", text: $customCloudURL)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { Task { await refreshModels() } }
                    }
                }
                HStack {
                    Text("API key:")
                    SecureField(provider == .custom ? "Paste your key (optional)" : "Paste your key", text: apiKeyBinding)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await refreshModels() } }
                }
                modelRow
                Text("For naming files, a small fast model is plenty and costs the least: Haiku, GPT mini, Gemini Flash. Loading the model list is free. Test connection sends one tiny request capped at 128 tokens.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                testRow
                Label("Only text goes to \(provider.displayName): the file name, words found in it, scene labels and metadata. Photos and videos themselves never leave your Mac. Your key is stored in the Keychain.", systemImage: "exclamationmark.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var modelRow: some View {
        HStack {
            if models.isEmpty {
                // No list came back (server off, key not accepted yet, or a custom server without /models):
                // let the model name be typed so Test connection still works.
                Text("Model:")
                TextField("Type a model name", text: $selectedModel)
                    .textFieldStyle(.roundedBorder)
            } else {
                Picker("Model:", selection: $selectedModel) {
                    if selectedModel.isEmpty { Text("Choose a model").tag("") }
                    if !selectedModel.isEmpty && !models.contains(selectedModel) { Text(selectedModel).tag(selectedModel) }
                    ForEach(models, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
            }

            Button(action: { Task { await refreshModels() } }) {
                if isLoadingModels { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
            }
            .help("Reload the model list")
            .accessibilityLabel("Reload the model list")
            .disabled(isLoadingModels)
        }
    }

    private var testRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: { Task { await runEngineTest() } }) {
                if isTesting { ProgressView().controlSize(.small) } else { Label("Test connection", systemImage: "bolt.horizontal") }
            }
            .disabled(isTesting || selectedModel.isEmpty)

            if let note = engineNote {
                Label(note.text, systemImage: note.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(note.ok ? Color.green : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func loadEngineSelection() {
        selectionToken += 1
        isLoadingModels = false
        isTesting = false
        selectedModel = UserDefaults.standard.string(forKey: EngineSettings.modelKey(for: engine, provider: provider)) ?? ""
        apiKey = engine == .cloud ? KeychainStore.read(account: EngineSettings.keychainAccount(for: provider)) : ""
        models = []
        engineNote = nil
        if engine == .ollama || engine == .lmStudio || (engine == .cloud && !apiKey.isEmpty) {
            Task { await refreshModels() }
        }
    }

    private func saveSelectedModel() {
        UserDefaults.standard.set(selectedModel, forKey: EngineSettings.modelKey(for: engine, provider: provider))
    }

    private func refreshModels() async {
        guard engine != .appleIntelligence else { return }
        // An answer that arrives after you switched engine or provider belongs to the old selection: drop it.
        let token = selectionToken
        isLoadingModels = true
        defer { if token == selectionToken { isLoadingModels = false } }
        let config = EngineSettings.config(namingTemplate: "", customInstructions: "")
        do {
            let list = try await ModelClient.listModels(engine: engine, base: config.endpoint, provider: provider, apiKey: apiKey)
            guard token == selectionToken else { return }
            models = list
            if list.isEmpty {
                engineNote = (engine == .cloud ? "No models came back for this key." : "\(engine.displayName) is running but has no models loaded.", false)
            } else {
                engineNote = nil
                if selectedModel.isEmpty || !list.contains(selectedModel) {
                    // Cloud: start from the provider's small, fast, low cost family. Local: the first model.
                    selectedModel = (engine == .cloud ? provider.recommendedModel(from: list) : nil) ?? list.first ?? ""
                }
            }
        } catch {
            guard token == selectionToken else { return }
            models = []
            var message = error.localizedDescription
            if message.hasPrefix("Couldn't reach"), engine == .ollama || engine == .lmStudio {
                message += " Open \(engine.displayName), start its local server, load a model, then press reload."
            }
            engineNote = (message, false)
        }
    }

    private func runEngineTest() async {
        let token = selectionToken
        isTesting = true
        defer { if token == selectionToken { isTesting = false } }
        let config = EngineSettings.config(namingTemplate: "", customInstructions: "")
        do {
            let note = try await ModelClient.test(config: config)
            guard token == selectionToken else { return }
            engineNote = (note, true)
        } catch {
            guard token == selectionToken else { return }
            engineNote = (error.localizedDescription, false)
        }
    }
    
    // Custom Polished Card Helper
    private func settingsCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(icon == "apple.intelligence" ? AnyShapeStyle(AppleIntelligenceStyle.gradient) : AnyShapeStyle(Color.accentColor))
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .black))
            }
            .foregroundStyle(.secondary)
            
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        // Cards are content, so they use a quiet system fill. Liquid Glass is kept for controls.
        .background(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.05), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.09), lineWidth: 1))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.2 : 0.05), radius: 10, x: 0, y: 5)
    }
    
    private func downloadAndInstall(version: String) {
        guard let url = latestDownloadURL else {
            // No DMG on this release: show its GitHub page instead.
            if let page = latestReleasePage { NSWorkspace.shared.open(page) }
            return
        }
        Task { @MainActor in
            isDownloading = true
            downloadProgress = 0
            defer { isDownloading = false }

            let destination = FileManager.default.temporaryDirectory.appendingPathComponent("Media-Organizer-Update.dmg")
            try? FileManager.default.removeItem(at: destination)

            do {
                let (tempURL, response) = try await URLSession.shared.download(from: url)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    updateMessage = "Download failed (HTTP \(http.statusCode))."
                    return
                }
                try FileManager.default.moveItem(at: tempURL, to: destination)
                NSWorkspace.shared.open(destination)
                updateMessage = "Downloaded. Drag Media Organizer into Applications to replace this version."
            } catch {
                updateMessage = "Download failed: \(error.localizedDescription)"
            }
        }
    }
    
    /// "v1.3.0-alpha" or "1.3.0" -> "1.3.0". Any other tag shape is ignored rather than guessed at.
    static func releaseVersion(fromTag tag: String) -> String? {
        guard let match = tag.firstMatch(of: /^v?(\d+(?:\.\d+){0,3})(?:-[A-Za-z0-9.]+)?$/) else { return nil }
        return String(match.1)
    }

    /// Compares versions part by part as numbers, so 1.10.0 is newer than 1.9.0 and 1.3 equals 1.3.0.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func checkForUpdates() {
        isCheckingForUpdates = true
        updateMessage = "Checking GitHub…"
        
        guard let url = URL(string: "https://api.github.com/repos/Thyfwx/Media-Organizer-Mac/releases/latest") else {
            isCheckingForUpdates = false
            return
        }
        
        URLSession.shared.dataTask(with: url) { data, response, error in
            DispatchQueue.main.async {
                isCheckingForUpdates = false
                
                if let data = data,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let tagName = json["tag_name"] as? String {
                    
                    let notes = json["body"] as? String

                    if let version = Self.releaseVersion(fromTag: tagName), Self.isNewer(version, than: currentVersion) {
                        let assets = json["assets"] as? [[String: Any]] ?? []
                        latestDownloadURL = assets
                            .compactMap { $0["browser_download_url"] as? String }
                            .first { $0.lowercased().hasSuffix(".dmg") }
                            .flatMap(URL.init(string:))
                            // Only ever download from GitHub over HTTPS.
                            .flatMap { $0.scheme == "https" && ($0.host == "github.com" || $0.host?.hasSuffix(".github.com") == true) ? $0 : nil }
                        latestReleasePage = (json["html_url"] as? String).flatMap(URL.init(string:))
                            .flatMap { $0.scheme == "https" && $0.host == "github.com" ? $0 : nil }
                        latestVersion = version
                        releaseNotes = notes
                        updateMessage = "Version \(version) is available."
                    } else {
                        updateMessage = "You are up to date."
                    }
                } else {
                    updateMessage = "Couldn't reach GitHub. Check your connection and try again."
                }
            }
        }.resume()
    }
}
