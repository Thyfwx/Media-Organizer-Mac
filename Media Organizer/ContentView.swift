//
//  ContentView.swift
//  Media Organizer
//
//  Created by Xavier Scott on 4/10/26.
//

import SwiftUI
import UniformTypeIdentifiers
import AppKit
import PDFKit
import Vision
import AVFoundation 
@preconcurrency import UserNotifications
import QuickLook
import QuickLookThumbnailing
import FoundationModels
import CryptoKit

// MARK: - Background: Aurora + Particles
//
// Continuous flowing background — wavy color bands (aurora) drift across with
// many small twinkling particles floating on top. Vertical gradient base derived
// from the palette so light mode isn't a flashbang of white.
//
// Settings locked in via slider tool: 8 bands, drift 49, blur 42, 190 particles,
// max size 80px, drift 14, opacity 0.61. Aurora palette. Defaults work in both
// light and dark mode (palette flips automatically).
struct FloatingNeonsView: View {
    @Environment(\.colorScheme) var colorScheme
    @AppStorage("backgroundStyle") private var backgroundStyle = "aurora"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var pausedAt: Date?
    @State private var pausedTotal: TimeInterval = 0

    // Tunable knobs — change these to retune without going back to the slider tool
    private let auroraBandCount = 8
    private let auroraBandDrift: Double = 49
    private let auroraBandBlur: CGFloat = 42
    private let particleCount = 190
    private let particleMaxSize: CGFloat = 80
    private let particleDrift: Double = 14
    private let particleOpacity: Double = 0.61
    private let lightBgTint: Double = 0.18   // 0 = white, 1 = full palette color (paler since 2026-12-17)

    private var palette: [Color] {
        if colorScheme == .dark {
            return [
                Color(red: 0.12, green: 0.45, blue: 0.40),
                Color(red: 0.15, green: 0.35, blue: 0.55),
                Color(red: 0.22, green: 0.25, blue: 0.55),
                Color(red: 0.35, green: 0.22, blue: 0.55),
                Color(red: 0.45, green: 0.22, blue: 0.48),
                Color(red: 0.22, green: 0.48, blue: 0.30),
                Color(red: 0.20, green: 0.40, blue: 0.48)
            ]
        } else {
            return [
                Color(red: 0.50, green: 0.90, blue: 0.80),   // teal
                Color(red: 0.50, green: 0.75, blue: 1.00),   // cyan
                Color(red: 0.55, green: 0.55, blue: 1.00),   // periwinkle
                Color(red: 0.75, green: 0.50, blue: 1.00),   // lavender
                Color(red: 0.95, green: 0.55, blue: 0.95),   // pink-purple
                Color(red: 0.55, green: 0.95, blue: 0.65),   // mint
                Color(red: 0.60, green: 0.85, blue: 0.92)    // ice blue
            ]
        }
    }

    var body: some View {
        Group {
            switch backgroundStyle {
            case "solid":
                baseColor
            case "glow":
                glow
            default:
                aurora
            }
        }
        .ignoresSafeArea()
    }

    private var baseColor: Color {
        Color(nsColor: colorScheme == .dark ? NSColor(srgbRed: 0.027, green: 0.031, blue: 0.039, alpha: 1) : .windowBackgroundColor)
    }

    /// An option in Settings: a plain window with a faint blue and pink glow behind the middle, the two
    /// glass cards from the app icon. Still, so it never competes with the files.
    private var glow: some View {
        GeometryReader { geo in
            let reach = max(geo.size.width, geo.size.height) * 0.55
            let strength = colorScheme == .dark ? 0.16 : 0.22
            ZStack {
                baseColor
                RadialGradient(
                    colors: [Color(red: 0.52, green: 0.70, blue: 1.0).opacity(strength), .clear],
                    center: UnitPoint(x: 0.36, y: 0.40), startRadius: 0, endRadius: reach
                )
                RadialGradient(
                    colors: [Color(red: 1.0, green: 0.60, blue: 0.80).opacity(strength), .clear],
                    center: UnitPoint(x: 0.66, y: 0.56), startRadius: 0, endRadius: reach
                )
            }
        }
    }

    private var auroraPaused: Bool { reduceMotion || controlActiveState == .inactive }

    private var aurora: some View {
        // Holds still when Reduce Motion is on or the window isn't active, and carries on from the same
        // frame afterwards. Time spent paused is taken out, so it never jumps ahead when it starts again
        // or when the screen behind it changes.
        TimelineView(.animation(paused: auroraPaused)) { timeline in
            let now = pausedAt ?? timeline.date
            let elapsed = now.timeIntervalSinceReferenceDate - pausedTotal
            Canvas { context, size in
                drawGradientBase(context: context, size: size)
                drawAuroraBands(context: context, size: size, elapsed: elapsed)
                drawParticles(context: context, size: size, elapsed: elapsed)
            }
        }
        .onChange(of: auroraPaused, initial: true) { _, paused in
            if paused {
                if pausedAt == nil { pausedAt = Date() }
            } else if let start = pausedAt {
                pausedTotal += Date().timeIntervalSince(start)
                pausedAt = nil
            }
        }
    }

    // MARK: - Layers

    private func drawGradientBase(context: GraphicsContext, size: CGSize) {
        let topColor: Color
        let bottomColor: Color
        let pal = palette
        if colorScheme == .dark {
            topColor    = Color(red: 0.08, green: 0.05, blue: 0.20)
            bottomColor = Color(red: 0.02, green: 0.02, blue: 0.06)
        } else if !pal.isEmpty {
            let topRef = pal[0]
            let botRef = pal[min(2, pal.count - 1)]
            topColor    = lerpColor(.white, topRef, lightBgTint)
            bottomColor = lerpColor(.white, botRef, lightBgTint)
        } else {
            topColor    = .white
            bottomColor = .white
        }
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: [topColor, bottomColor]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )
    }

    private func drawAuroraBands(context: GraphicsContext, size: CGSize, elapsed: Double) {
        let pal = palette
        guard !pal.isEmpty else { return }
        // Lay everything out in a fixed world the window only reveals, so resizing never moves a band.
        let world = CGSize(width: max(size.width, 1600), height: max(size.height, 1000))

        for band in 0..<auroraBandCount {
            let seed = Double(band) + 1.0
            let baseY = world.height * (0.10 + Double(band) / Double(auroraBandCount) * 0.85)
            let yOsc = sin(elapsed * 0.10 + seed * 0.5) * world.height * 0.07
            let yPos = baseY + yOsc

            let xRange = world.width * 2.0
            var xPhase = (elapsed * auroraBandDrift * 0.15 + seed * 100)
                            .truncatingRemainder(dividingBy: xRange)
            if xPhase < 0 { xPhase += xRange }
            let xPos = xPhase - world.width * 0.5

            let bandWidth = world.width * 1.2
            let bandHeight = world.height * 0.4

            var colorPhase = (elapsed * 0.018 + seed * 0.4)
                                .truncatingRemainder(dividingBy: Double(pal.count))
            if colorPhase < 0 { colorPhase += Double(pal.count) }
            let cFromIdx = Int(colorPhase) % pal.count
            let cToIdx = (cFromIdx + 1) % pal.count
            let cT = colorPhase - Double(cFromIdx)
            let bandColor = lerpColor(pal[cFromIdx], pal[cToIdx], smoothStep(cT))

            let opacity = colorScheme == .dark ? 0.80 : 0.30
            let pos = CGPoint(x: xPos, y: yPos)
            let rect = CGRect(x: pos.x - bandWidth/2, y: pos.y - bandHeight/2,
                              width: bandWidth, height: bandHeight)

            context.drawLayer { layerCtx in
                if auroraBandBlur > 0.5 {
                    layerCtx.addFilter(.blur(radius: auroraBandBlur))
                }
                layerCtx.fill(
                    Path(ellipseIn: rect),
                    with: .radialGradient(
                        Gradient(colors: [bandColor.opacity(opacity), bandColor.opacity(0)]),
                        center: pos, startRadius: 0, endRadius: max(bandWidth, bandHeight) / 2
                    )
                )
            }
        }
    }

    private func drawParticles(context: GraphicsContext, size: CGSize, elapsed: Double) {
        let pal = palette
        guard !pal.isEmpty else { return }
        // Same fixed world as the bands: particles keep their place while the window is resized.
        let world = CGSize(width: max(size.width, 1600), height: max(size.height, 1000))

        for i in 0..<particleCount {
            let seed = Double(i + 500) + 1.0
            let sx = pseudoRandom(seed * 12.9898) * world.width
            let sy = pseudoRandom(seed * 78.233) * world.height

            let vAng = pseudoRandom(seed * 39.346) * .pi * 2
            let vMag = (0.3 + pseudoRandom(seed * 56.78) * 0.7) * particleDrift
            let vx = cos(vAng) * vMag
            let vy = sin(vAng) * vMag

            let pad: CGFloat = particleMaxSize
            let dx = sx + vx * elapsed
            let dy = sy + vy * elapsed
            let wx = ((dx.truncatingRemainder(dividingBy: world.width + 2 * pad)) + world.width + 2 * pad)
                        .truncatingRemainder(dividingBy: world.width + 2 * pad) - pad
            let wy = ((dy.truncatingRemainder(dividingBy: world.height + 2 * pad)) + world.height + 2 * pad)
                        .truncatingRemainder(dividingBy: world.height + 2 * pad) - pad

            let sizeRand = pseudoRandom(seed * 91.345)
            let pSize = particleMaxSize * (0.15 + sizeRand * sizeRand * 0.85)

            let twinkleRate = 0.4 + pseudoRandom(seed * 33.0) * 1.6
            let twinklePhase = sin(elapsed * twinkleRate + seed * 2.3)
            let twinkle = 0.25 + 0.75 * (0.5 + 0.5 * twinklePhase)

            let colorIdx = Int(pseudoRandom(seed * 47.123) * Double(pal.count)) % pal.count
            let color = pal[colorIdx]
            let opacity = particleOpacity * twinkle * (colorScheme == .dark ? 1 : 0.6)

            let pos = CGPoint(x: wx, y: wy)
            let rect = CGRect(x: pos.x - pSize/2, y: pos.y - pSize/2, width: pSize, height: pSize)

            context.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(colors: [
                        color.opacity(opacity),
                        color.opacity(opacity * 0.4),
                        color.opacity(0)
                    ]),
                    center: pos, startRadius: 0, endRadius: pSize/2
                )
            )
        }
    }

    // MARK: - Helpers

    private func pseudoRandom(_ seed: Double) -> Double {
        let s = sin(seed) * 43758.5453
        return s - floor(s)
    }

    private func smoothStep(_ t: Double) -> Double {
        let c = max(0, min(1, t))
        return c * c * (3 - 2 * c)
    }

    private func lerpColor(_ a: Color, _ b: Color, _ t: Double) -> Color {
        guard let na = NSColor(a).usingColorSpace(.deviceRGB),
              let nb = NSColor(b).usingColorSpace(.deviceRGB) else { return a }
        let r = na.redComponent   * (1 - t) + nb.redComponent   * t
        let g = na.greenComponent * (1 - t) + nb.greenComponent * t
        let bl = na.blueComponent * (1 - t) + nb.blueComponent  * t
        return Color(red: r, green: g, blue: bl)
    }
}

struct ContentView: View {
    @State private var isDropTargeted = false
    @State private var queuedFiles: [URL] = []
    @State private var proposedChanges: [ProposedChange] = []
    @State private var processedHistory: [ProcessedFileRecord] = []
    
    @State private var isProcessing = false
    @State private var isReviewing = false
    @State private var totalFiles = 0
    @State private var processedFilesCount = 0
    @State private var statusMessage = ""
    @State private var lastError: String? = nil
    @State private var isApplying = false
    @State private var showHistory = false
    @State private var shouldStop = false
    @State private var showFileChooser = false
    /// The chooser reopens in the folder the files were last chosen from.
    @AppStorage("lastChooserFolder") private var lastChooserFolder: String = ""

    /// The file shown in Quick Look from the review screen.
    @State private var previewURL: URL?
    /// The files renamed by the last Apply, for Undo. Replaced by the next Apply, cleared once undone.
    @State private var lastBatch: [ProcessedFileRecord] = []
    @MainActor private static var clearedUndoStore = false
    @State private var isUndoing = false
    /// Review screen state: grouping, a count for the Apply progress, and whether anything was edited.
    @State private var groupByCategory = false
    @State private var appliedCount = 0
    @State private var reviewEdited = false
    @State private var confirmDiscard = false
    /// The intro line under the drop title shows only to someone new, after an update, or after a long break.
    @AppStorage("welcomeSeenVersion") private var welcomeSeenVersion = ""
    @AppStorage("lastOpenedAt") private var lastOpenedAt: Double = 0
    @State private var showWelcome = false
    
    @State private var securedURLs: [URL] = []
    @State private var securedFolders: [URL] = []
    
    // Read here so the engine badge redraws the moment Settings changes the engine, provider or model.
    @AppStorage("engine") private var engineRaw = LLMEngineType.appleIntelligence.rawValue
    @AppStorage("cloudProvider") private var providerRaw = CloudProvider.openAI.rawValue
    @AppStorage("namingTemplate") private var namingTemplate: String = "Descriptive Name"
    @AppStorage("customInstructions") private var customInstructions: String = ""
    @AppStorage("createSubfolders") private var createSubfolders: Bool = false
    @AppStorage("applyFinderTags") private var applyFinderTags: Bool = true
    
    @AppStorage("enableSounds") private var enableSounds: Bool = true
    @AppStorage("enableNotifications") private var enableNotifications: Bool = true
    @AppStorage("defaultCategory") private var defaultCategory: String = "Organized"
    
    @Environment(\.colorScheme) var colorScheme
    
    var body: some View {
        ZStack {
            FloatingNeonsView()
            
            VStack(spacing: 0) {
                // Room for the window buttons and toolbar, which sit over the content.
                Color.clear.frame(height: 52)

                if let message = lastError {
                    errorBanner(message)
                }

                if isReviewing { reviewScreen } else { mainScreen }
            }
            .transition(.asymmetric(insertion: .opacity, removal: .opacity))

            // The whole window takes drops; this outline shows it while files hover over it.
            if isDropTargeted && !isReviewing && !isProcessing {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                    .padding(EdgeInsets(top: 58, leading: 14, bottom: 14, trailing: 14))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 450, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity)
        .toolbar {
            ToolbarSpacer(.flexible)
            ToolbarItem(placement: .primaryAction) {
                engineBadge
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.fixed)
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: { showHistory.toggle() }) { Label("History", systemImage: "clock.arrow.circlepath") }
                    .disabled(processedHistory.isEmpty)
                    .help(processedHistory.isEmpty ? "Files you rename show up here" : "Recently renamed files")
                    .popover(isPresented: $showHistory, arrowEdge: .bottom) { historyPopover }
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                    .help("Settings")
            }
        }
        .dropDestination(for: URL.self) { items, _ in
            enqueue(items)
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .fileImporter(isPresented: $showFileChooser, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, let first = urls.first {
                lastChooserFolder = first.deletingLastPathComponent().path
                enqueue(urls)
            }
        }
        .fileDialogDefaultDirectory(lastChooserFolder.isEmpty ? nil : URL(fileURLWithPath: lastChooserFolder, isDirectory: true))
        .onAppear {
            // Undo only lasts until the app quits, so saved originals from an earlier run are not needed.
            // Once per launch: a window reappearing must not remove the current batch's originals.
            if !Self.clearedUndoStore {
                Self.clearedUndoStore = true
                FileProcessor.clearUndoStore()
            }
            let now = Date().timeIntervalSince1970
            let longBreak = lastOpenedAt > 0 && now - lastOpenedAt > 30 * 24 * 3600
            showWelcome = welcomeSeenVersion != AppInfo.version || longBreak
            welcomeSeenVersion = AppInfo.version
            lastOpenedAt = now
        }
        .onReceive(NotificationCenter.default.publisher(for: .chooseFilesRequested)) { _ in
            if !isReviewing && !isProcessing { showFileChooser = true }
        }
    }

    /// Adds dropped or chosen files to the queue. Folders are read all the way down, but never the inside
    /// of a package (an app, a Photos library, a bundle): renaming the files in there breaks it.
    /// A file already in the queue is not added twice.
    @discardableResult
    private func enqueue(_ items: [URL]) -> Bool {
        guard !isReviewing && !isProcessing else { return false }
        var seen = Set(queuedFiles.map { $0.standardizedFileURL.path })
        var gatheredURLs: [URL] = []
        func add(_ fileURL: URL) {
            if seen.insert(fileURL.standardizedFileURL.path).inserted { gatheredURLs.append(fileURL) }
        }
        for url in items {
            if url.startAccessingSecurityScopedResource() { securedURLs.append(url) }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isPackage == true { continue }
            if values?.isDirectory == true {
                let keys: [URLResourceKey] = [.isDirectoryKey]
                if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                    for case let fileURL as URL in enumerator where (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false {
                        add(fileURL)
                    }
                }
            } else if values != nil {
                add(url)
            }
        }
        guard !gatheredURLs.isEmpty else { return false }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
            queuedFiles.append(contentsOf: gatheredURLs)
            totalFiles = queuedFiles.count
        }
        return true
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(message).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(action: { lastError = nil }) { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)) }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss message")
        }
        .padding(12)
        .glassSurface(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 35)
    }

    private var mainTitle: String {
        if isProcessing { return "Analyzing \(min(processedFilesCount + 1, max(totalFiles, 1))) of \(max(totalFiles, 1))" }
        if queuedFiles.isEmpty { return "Drop Files or Folders Here" }
        return "\(queuedFiles.count) \(queuedFiles.count == 1 ? "File" : "Files") Ready"
    }

    private var mainSubtitle: String {
        if !statusMessage.isEmpty { return statusMessage }
        if queuedFiles.isEmpty {
            return showWelcome ? "Photos, videos, music and documents get clear new names. You check every change before anything is renamed." : ""
        }
        return "Press Analyze for suggested names. Nothing changes until you apply."
    }

    var mainScreen: some View {
        VStack(spacing: 18) {
            Spacer()
            // Clicking the disc opens the chooser too, so it never looks clickable without doing anything.
            Button(action: { showFileChooser = true }) {
                ZStack {
                    Color.clear
                        .frame(width: 120, height: 120)
                        .glassSurface(Circle(), interactive: !isProcessing, highlight: isDropTargeted)
                    Image(systemName: isProcessing ? "sparkles" : "tray.and.arrow.down.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(.primary)
                        .symbolRenderingMode(.hierarchical)
                        .symbolEffect(.pulse, isActive: isProcessing)
                }
            }
            .buttonStyle(.plain)
            .disabled(isProcessing)
            .scaleEffect(isDropTargeted ? 1.06 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isDropTargeted)
            .help(isProcessing ? "" : "Choose files or folders")
            .accessibilityLabel("Choose files or folders")

            VStack(spacing: 8) {
                // No animation on the words themselves: a cross fade laid the old and new titles over each other.
                Text(mainTitle)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.primary)
                    .transaction { $0.animation = nil }
                if isProcessing {
                    ProgressView(value: Double(processedFilesCount), total: Double(max(totalFiles, 1)))
                        .progressViewStyle(.linear)
                        .frame(width: 280)
                        .padding(.vertical, 2)
                }
                if !mainSubtitle.isEmpty {
                    Text(mainSubtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: 420)
                    .transaction { $0.animation = nil }
                }
            }

            if !isProcessing {
                HStack(spacing: 12) {
                    Button(action: { showFileChooser = true }) {
                        Label(queuedFiles.isEmpty ? "Choose Files…" : "Add More…", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.glass)

                    if queuedFiles.isEmpty && !lastBatch.isEmpty {
                        Button(action: { undoLastBatch() }) {
                            Label("Undo Last Rename", systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(.glass)
                        .disabled(isUndoing || isApplying)
                        .help("Put the \(lastBatch.count) files from the last Apply back to their old names and folders")
                    }

                    if !queuedFiles.isEmpty {
                        Button(action: { withAnimation(.spring()) { queuedFiles = []; totalFiles = 0 } }) {
                            Label("Clear", systemImage: "xmark")
                        }
                        .buttonStyle(.glass)

                        Button(action: { processFiles() }) {
                            Label("Analyze", systemImage: "wand.and.stars")
                                .padding(.horizontal, 8)
                        }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .controlSize(.extraLarge)

                settingsSummary
                    .padding(.top, 6)
            } else {
                // Stops after the file being read now; what is done so far goes to review.
                Button(action: { shouldStop = true }) {
                    Label(shouldStop ? "Stopping…" : "Stop", systemImage: "stop.fill")
                }
                .buttonStyle(.glass)
                .font(.system(size: 15, weight: .semibold))
                .controlSize(.extraLarge)
                .disabled(shouldStop)
                .keyboardShortcut(.cancelAction)
            }
            Spacer()
        }
        .padding(40)
    }

    var reviewScreen: some View {
        // Worked out once per redraw, not once per row.
        let clashes = clashes
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Review Changes").font(.system(size: 24, weight: .semibold))
                    Text("\(includedCount) of \(proposedChanges.count) \(proposedChanges.count == 1 ? "file" : "files") will be renamed. Click a name to change it, or the picture to preview the file.")
                        .foregroundStyle(.secondary).font(.system(size: 13))
                }
                // One row when there is room; in a narrow window the notes move to a second row.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        reviewToggles
                        Spacer(minLength: 8)
                        reviewNotes(clashCount: clashes.count)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 16) { reviewToggles }
                        HStack(spacing: 16) { reviewNotes(clashCount: clashes.count) }
                    }
                }
                .font(.system(size: 13))
                .disabled(isApplying)
            }
            .padding(.horizontal, 32)
            .padding(.top, 12)
            .padding(.bottom, 14)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if groupByCategory {
                        ForEach(reviewCategories, id: \.self) { category in
                            Text(category)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 10)
                                .padding(.leading, 4)
                            ForEach(proposedChanges.filter { $0.category == category }) { change in
                                reviewRow(change, clashes: clashes)
                            }
                        }
                    } else {
                        ForEach(proposedChanges) { change in
                            reviewRow(change, clashes: clashes)
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 20)
            }
            .disabled(isApplying)

            Divider()
            HStack(spacing: 12) {
                if isApplying {
                    ProgressView(value: Double(appliedCount), total: Double(max(includedCount, 1)))
                        .progressViewStyle(.linear)
                        .frame(minWidth: 50, maxWidth: 160)
                    Text("Renaming \(min(appliedCount + 1, includedCount)) of \(includedCount)")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(-1)
                }
                Spacer()
                Button("Cancel") { requestCancel() }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
                    .disabled(isApplying)
                Button(action: { applyChanges() }) {
                    Text(includedCount == proposedChanges.count ? "Apply All Changes" : "Apply \(includedCount) \(includedCount == 1 ? "Change" : "Changes")")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glassProminent)
                .disabled(isApplying || includedCount == 0)
            }
            .font(.system(size: 14, weight: .semibold))
            .controlSize(.large)
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
            .background(.ultraThinMaterial)
        }
        .quickLookPreview($previewURL, in: proposedChanges.map(\.originalURL))
        .confirmationDialog("Discard this review?", isPresented: $confirmDiscard) {
            Button("Discard Changes", role: .destructive) { cancelAll() }
            Button("Keep Reviewing", role: .cancel) {}
        } message: {
            Text("Your edits are lost and no files are renamed.")
        }
    }

    private func reviewRow(_ change: ProposedChange, clashes: Set<UUID>) -> some View {
        ProposedChangeRow(
            change: binding(for: change),
            nameClash: clashes.contains(change.id),
            destination: destinationText(for: change),
            destinationPath: destinationPath(for: change),
            movesToFolder: createSubfolders
        ) { previewURL = change.originalURL }
    }

    /// Where Apply will put the file, worked out the same way FileProcessor does it.
    private func destinationText(for change: ProposedChange) -> String {
        let parent = change.originalURL.deletingLastPathComponent().lastPathComponent
        if createSubfolders { return "\(parent) › \(FileProcessor.folderName(forCategory: change.category))" }
        return parent
    }

    /// The full folder path, for the tooltip, so two folders with the same name can be told apart.
    private func destinationPath(for change: ProposedChange) -> String {
        let parent = change.originalURL.deletingLastPathComponent()
        let folder = createSubfolders ? parent.appendingPathComponent(FileProcessor.folderName(forCategory: change.category)) : parent
        return (folder.path as NSString).abbreviatingWithTildeInPath
    }

    private var reviewCategories: [String] {
        var seen = Set<String>()
        return proposedChanges.map(\.category).filter { seen.insert($0).inserted }.sorted()
    }

    @ViewBuilder private var reviewToggles: some View {
        Toggle(sources: changesBinding, isOn: \.isIncluded) { Text("Select All") }
            .toggleStyle(.checkbox)
            .fixedSize()
        Toggle("Group by Category", isOn: $groupByCategory)
            .toggleStyle(.checkbox)
            .fixedSize()
    }

    @ViewBuilder private func reviewNotes(clashCount: Int) -> some View {
        if copyCountInReview > 0 {
            Button("Skip \(copyCountInReview) \(copyCountInReview == 1 ? "Copy" : "Copies")") { skipCopies() }
                .fixedSize()
                .help("Untick files that are exact copies of another file in this batch. They stay as they are.")
        }
        if clashCount > 0 {
            Label("\(clashCount) share a name", systemImage: "equal.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize()
                .help("Some files would get the same new name in the same folder. Apply adds (1) to keep them apart. Change a name to fix it.")
        }
        if fallbackCountInReview > 0 {
            Label("\(fallbackCountInReview) not named by the AI", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.multicolor)
                .fixedSize()
                .help("These were named from keywords or kept their old name. Hold the pointer over a mark to see why.")
        }
    }

    private var copyCountInReview: Int { proposedChanges.filter { $0.duplicateOf != nil && $0.isIncluded }.count }

    private func skipCopies() {
        for index in proposedChanges.indices where proposedChanges[index].duplicateOf != nil {
            proposedChanges[index].isIncluded = false
        }
        reviewEdited = true
    }

    /// Ticked files that would land on the same name in the same folder (FileProcessor would add "(1)").
    private var clashes: Set<UUID> {
        var groups: [String: [UUID]] = [:]
        for change in proposedChanges where change.isIncluded {
            let name = FileProcessor.safeFileName(change.proposedName, fallback: change.originalURL.deletingPathExtension().lastPathComponent)
            let key = "\(destinationPath(for: change))/\(name).\(change.originalURL.pathExtension)"
            // Most Mac disks treat Photo.jpg and photo.jpg as the same name; case sensitive disks don't.
            let caseSensitive = (try? change.originalURL.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) == true
            groups[caseSensitive ? key : key.lowercased(), default: []].append(change.id)
        }
        return Set(groups.values.filter { $0.count > 1 }.flatMap { $0 })
    }

    private var fallbackCountInReview: Int { proposedChanges.filter { $0.fallbackReason != nil }.count }

    /// The whole list, for Select All. Any change through it counts as an edit worth asking about.
    private var changesBinding: Binding<[ProposedChange]> {
        Binding(
            get: { proposedChanges },
            set: { proposedChanges = $0; reviewEdited = true }
        )
    }

    /// Asks first when the review has edits, so a stray Cancel doesn't throw them away.
    private func requestCancel() {
        guard !isApplying else { return }
        if reviewEdited { confirmDiscard = true } else { cancelAll() }
    }

    private var includedCount: Int { proposedChanges.filter(\.isIncluded).count }

    /// A row's binding finds its change by id, not by position. A position binding crashed (index out of
    /// range) when the list was cleared while a name field still had focus.
    private func binding(for change: ProposedChange) -> Binding<ProposedChange> {
        Binding(
            get: { proposedChanges.first { $0.id == change.id } ?? change },
            set: { newValue in
                if let index = proposedChanges.firstIndex(where: { $0.id == change.id }) {
                    proposedChanges[index] = newValue
                    reviewEdited = true
                }
            }
        )
    }

    /// Commits a name being typed, so the list can be cleared safely.
    private func endEditing() {
        NSApp.keyWindow?.makeFirstResponder(nil)
    }
    
    private func cancelAll() {
        guard !isApplying else { return }
        endEditing()
        withAnimation(.spring()) { isReviewing = false; proposedChanges = []; queuedFiles = []; reviewEdited = false }
    }

    /// Live-checks Apple Intelligence availability on this machine so the badge
    /// tells the truth (AI on supported hardware, keyword naming on everything else).
    private var engineBadgeText: String {
        let engine = LLMEngineType(rawValue: engineRaw) ?? .appleIntelligence
        switch engine {
        case .appleIntelligence:
            if case .available = SystemLanguageModel.default.availability { return "Apple Intelligence" }
            return "Quick Naming"
        case .cloud:
            return (CloudProvider(rawValue: providerRaw) ?? .openAI).displayName
        case .ollama, .lmStudio:
            return engine.displayName
        }
    }

    /// The naming engine, shown quietly in the toolbar.
    private var engineBadge: some View {
        let text = engineBadgeText
        return HStack(spacing: 5) {
            if text == "Apple Intelligence" {
                Image(systemName: "apple.intelligence")
                    .foregroundStyle(AppleIntelligenceStyle.gradient)
                    .symbolEffect(.pulse, isActive: isProcessing)
            } else {
                Image(systemName: "cpu").foregroundStyle(.secondary)
            }
            Text(text).foregroundStyle(.secondary)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 6)
        .help("The engine that suggests names. Change it in Settings, AI Engine.")
        .accessibilityElement(children: .combine)
    }

    /// One line under the buttons that says what Apply will do, so nobody has to open Settings to know.
    private var settingsSummary: some View {
        HStack(spacing: 14) {
            Label(namingRuleName, systemImage: "textformat")
            Label(createSubfolders ? "Sorted into folders" : "Kept in place", systemImage: createSubfolders ? "folder" : "pin")
            Label(applyFinderTags ? "Finder tags on" : "Finder tags off", systemImage: "tag")
            SettingsLink { Text("Change") }
                .buttonStyle(.link)
                .foregroundStyle(Color.accentColor)
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }

    private var namingRuleName: String {
        switch namingTemplate {
        case let t where t.hasPrefix("Concise"): return "Concise names"
        case let t where t.hasPrefix("YYYY-MM-DD"): return "Date first"
        case let t where t.hasPrefix("Category -"): return "Category first"
        case let t where t.hasPrefix("SEO"): return "Web style names"
        case let t where t.hasPrefix("Music"): return "Music names"
        default: return "Descriptive names"
        }
    }
    
    private func processFiles() {
        Task {
            isProcessing = true; shouldStop = false; processedFilesCount = 0; lastError = nil
            let config = EngineSettings.config(namingTemplate: namingTemplate, customInstructions: customInstructions)
            let llm = LLMService(config: config)

            var changes: [ProposedChange] = []
            var failedCount = 0
            var fallbackCount = 0
            var firstFallbackReason: String?
            var firstError: String? = nil
            let files = queuedFiles

            // Exact copies are found first: a copy reuses its original's name instead of being analyzed again,
            // which is faster and gives both the same name.
            statusMessage = "Checking for copies"
            let copies = shouldStop ? [:] : await Self.findExactCopies(files)

            // Reads a file's picture and contents. The next file is read while the AI names the current one.
            func prepare(_ url: URL) -> Task<(NSImage?, String?), Never> {
                Task { (await generateThumbnail(for: url), await extractContentPreview(from: url)) }
            }
            let toAnalyze = files.filter { copies[$0] == nil }
            var prepared: [URL: Task<(NSImage?, String?), Never>] = [:]
            if !shouldStop, let first = toAnalyze.first { prepared[first] = prepare(first) }

            for url in files {
                if shouldStop { break }
                let ext = url.pathExtension.lowercased()
                statusMessage = url.lastPathComponent

                if let original = copies[url], let source = changes.first(where: { $0.originalURL == original }) {
                    // A copy of a file that couldn't be named keeps its own name rather than taking the other's.
                    let name = source.fallbackReason == nil ? source.proposedName : url.deletingPathExtension().lastPathComponent
                    var copy = ProposedChange(originalURL: url, proposedName: name, category: source.category, artist: source.artist, title: source.title, album: source.album, tags: source.tags, thumbnail: source.thumbnail, fallbackReason: source.fallbackReason)
                    copy.duplicateOf = "\(original.deletingLastPathComponent().lastPathComponent)/\(original.lastPathComponent)"
                    changes.append(copy)
                    processedFilesCount += 1
                    continue
                }

                print("📂 [STEP 1] Starting analysis: \(url.lastPathComponent) (.\(ext))")
                let job = prepared.removeValue(forKey: url) ?? prepare(url)
                if !shouldStop, let index = toAnalyze.firstIndex(of: url), index + 1 < toAnalyze.count {
                    let next = toAnalyze[index + 1]
                    if prepared[next] == nil { prepared[next] = prepare(next) }
                }
                let (thumbnail, preview) = await job.value
                print("📂 [STEP 5] Thumbnail \(thumbnail != nil), preview \(preview?.count ?? 0) chars")

                do {
                    print("📂 [STEP 6] Calling LLMService.analyzeFile…")
                    let metadata = try await llm.analyzeFile(name: url.lastPathComponent, contentPreview: preview)
                    print("📂 [STEP 7] Analysis returned: \(metadata.proposedName) [\(metadata.category)]")
                    if let reason = metadata.fallbackReason {
                        fallbackCount += 1
                        if firstFallbackReason == nil { firstFallbackReason = reason }
                    }
                    changes.append(ProposedChange(originalURL: url, proposedName: metadata.proposedName, category: metadata.category, artist: metadata.artist, title: metadata.title, album: metadata.album, tags: metadata.tags, thumbnail: thumbnail, fallbackReason: metadata.fallbackReason))
                    print("📂 [STEP 8] Appended to changes")
                } catch {
                    failedCount += 1
                    if firstError == nil { firstError = error.localizedDescription }
                    print("⚠️ Analysis failed for \(url.lastPathComponent): \(error)")
                    changes.append(ProposedChange(originalURL: url, proposedName: url.deletingPathExtension().lastPathComponent, category: defaultCategory, artist: nil, title: nil, album: nil, thumbnail: thumbnail, fallbackReason: "Couldn't be analyzed, so the original name is kept. \(error.localizedDescription)"))
                }
                processedFilesCount += 1
            }
            if failedCount > 0 {
                lastError = "\(failedCount) file\(failedCount == 1 ? "" : "s") couldn't be analyzed — original names kept. (\(firstError ?? "unknown error"))"
            } else if fallbackCount > 0 {
                lastError = "\(fallbackCount) file\(fallbackCount == 1 ? "" : "s") named with quick keyword naming. \(firstFallbackReason ?? "")"
            }
            let notRead = queuedFiles.count - changes.count
            if notRead > 0 {
                let stopNote = "Stopped after \(changes.count) of \(queuedFiles.count). The other \(notRead) weren't analyzed and aren't in this review."
                lastError = lastError.map { "\(stopNote) \($0)" } ?? stopNote
            }
            for job in prepared.values { job.cancel() }
            reviewEdited = false
            withAnimation(.spring()) { proposedChanges = changes; isProcessing = false; isReviewing = true; statusMessage = "" }
        }
    }
    
    private func applyChanges() {
        guard !isApplying else { return }
        endEditing()
        isApplying = true
        lastError = nil
        Task {
            defer { isApplying = false }
            print("🔧 [APPLY] applyChanges called for \(proposedChanges.count) files")
            statusMessage = "Renaming files..."
            let processor = FileProcessor()
            var successCount = 0
            var failCount = 0
            var tagWarningCount = 0
            var firstError: String?
            var firstTagWarning: String?
            var batch: [ProcessedFileRecord] = []
            appliedCount = 0

            for change in proposedChanges where change.isIncluded {
                print("🔧 [APPLY] Processing: \(change.originalURL.lastPathComponent) → \(change.proposedName)")
                print("🔧 [APPLY]   destination dir: \(change.originalURL.deletingLastPathComponent().path)")
                do {
                    let result = try await processor.process(
                        file: change.originalURL,
                        with: change.toMetadata,
                        createFolders: createSubfolders,
                        applyTags: applyFinderTags
                    )
                    let finalURL = result.url
                    print("✅ [APPLY] Renamed → \(finalURL.path)")
                    successCount += 1
                    if let warning = result.tagWarning {
                        tagWarningCount += 1
                        if firstTagWarning == nil { firstTagWarning = warning }
                    }
                    let record = ProcessedFileRecord(
                        dateProcessed: Date(),
                        originalURL: change.originalURL,
                        originalName: change.originalURL.lastPathComponent,
                        finalURL: finalURL,
                        category: change.category,
                        summary: change.proposedName,
                        originalTags: result.originalTags
                    )
                    var saved = record
                    saved.createdFolder = result.createdFolder
                    saved.originalBackup = result.originalBackup
                    saved.exportedSignature = result.exportedSignature
                    processedHistory.append(saved)
                    batch.append(saved)
                } catch {
                    failCount += 1
                    if firstError == nil { firstError = error.localizedDescription }
                    print("❌ [APPLY] Failed to rename \(change.originalURL.lastPathComponent): \(error)")
                }
                appliedCount += 1
            }

            print("🔧 [APPLY] Done — success: \(successCount), failed: \(failCount)")
            if !batch.isEmpty {
                // Only the newest batch can be undone, so older saved originals are no longer needed.
                lastBatch = batch
                FileProcessor.clearUndoStore(keeping: batch.compactMap(\.originalBackup))
            }

            if failCount > 0 {
                lastError = "\(failCount) file\(failCount == 1 ? "" : "s") couldn't be renamed. \(firstError ?? "")"
            } else if tagWarningCount > 0 {
                lastError = "\(tagWarningCount) file\(tagWarningCount == 1 ? "" : "s") renamed, but Finder tags couldn't be applied. \(firstTagWarning ?? "")"
            }

            if enableSounds { CompletionAlert.playSound() }
            if enableNotifications { postCompletionNotification(renamed: successCount, failed: failCount) }

            withAnimation {
                isReviewing = false
                proposedChanges = []
                queuedFiles = []
                reviewEdited = false
                statusMessage = failCount == 0
                    ? "Renamed \(successCount == 1 ? "1 file" : "all \(successCount) files")."
                    : "Renamed \(successCount) of \(successCount + failCount). Check error message."
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            withAnimation { statusMessage = "" }
        }
    }

    /// Puts every file from the last Apply back, newest first. A file that can't go back is reported and kept.
    private func undoLastBatch() {
        guard !isUndoing, !lastBatch.isEmpty else { return }
        isUndoing = true
        lastError = nil
        Task {
            defer { isUndoing = false }
            let processor = FileProcessor()
            var restored = 0
            var kept: [ProcessedFileRecord] = []
            var firstError: String?
            for record in lastBatch.reversed() {
                do {
                    try await processor.undo(record)
                    restored += 1
                    processedHistory.removeAll { $0.id == record.id }
                } catch {
                    kept.append(record)
                    if firstError == nil { firstError = error.localizedDescription }
                }
            }
            lastBatch = kept.reversed()
            if let firstError {
                lastError = "\(kept.count) file\(kept.count == 1 ? "" : "s") couldn't be put back. \(firstError)"
            }
            withAnimation { statusMessage = "Put back \(restored) file\(restored == 1 ? "" : "s")" }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            withAnimation { statusMessage = "" }
        }
    }
    
    /// One line summary banner after a batch.
    private func postCompletionNotification(renamed: Int, failed: Int) {
        CompletionAlert.postNotification(body: failed == 0
            ? "Renamed \(renamed) file\(renamed == 1 ? "" : "s")."
            : "Renamed \(renamed), \(failed) couldn't be renamed.")
    }

    private func generateThumbnail(for url: URL) async -> NSImage? {
        // Use the async generateBestRepresentation which fires exactly once.
        // Previous code with representationTypes: .all could fire the callback
        // up to 3 times (icon, lowQuality, thumbnail) — risking double-resume
        // of CheckedContinuation → trap.
        // Only pictures, videos and PDFs get a picture. A text file's thumbnail is a mostly white page, so
        // review shows the Finder icon for everything else (nil here).
        let type = UTType(filenameExtension: url.pathExtension)
        guard let type, type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .pdf) else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 300, height: 300),
            scale: 2.0,
            representationTypes: .thumbnail
        )
        do {
            let rep = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            return rep.nsImage
        } catch {
            print("⚠️ Thumbnail error: \(error.localizedDescription)")
            return nil
        }
    }
    
    /// Finds files that are byte for byte the same as an earlier file in the list. Only files of equal size
    /// are read and hashed, so a batch with no copies costs nothing. Returns copy -> first file.
    private nonisolated static func findExactCopies(_ urls: [URL]) async -> [URL: URL] {
        await Task.detached(priority: .userInitiated) {
            var bySize: [Int: [URL]] = [:]
            for url in urls {
                if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    bySize[size, default: []].append(url)
                }
            }
            var result: [URL: URL] = [:]
            for group in bySize.values where group.count > 1 {
                var firstByHash: [String: URL] = [:]
                for url in group {
                    guard let hash = sha256(of: url) else { continue }
                    if let first = firstByHash[hash] { result[url] = first } else { firstByHash[hash] = url }
                }
            }
            return result
        }.value
    }

    private nonisolated static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        // A read error gives no hash at all, never a partial one that could match another file.
        do {
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        } catch {
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The only audio and video tags used for naming. Everything else stays out, above all the
    /// location tag phones save in a video, which must never reach an engine or a name.
    private nonisolated static let namingTags: Set<AVMetadataKey> = [
        .commonKeyTitle, .commonKeyArtist, .commonKeyAlbumName, .commonKeyCreator, .commonKeyAuthor,
        .commonKeySubject, .commonKeyDescription, .commonKeyType, .commonKeyCreationDate, .commonKeyModel
    ]

    /// On-device text and scene classification for one image, shared by photos and video frames.
    /// Only text and classification run: the face, animal and barcode requests crashed libdispatch
    /// on some image types (esp. GIFs), so re-enable them one at a time if they are ever needed.
    private nonisolated static func visionPass(_ cgImage: CGImage) -> (text: String, labels: [String]) {
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        let classifyRequest = VNClassifyImageRequest()
        try? handler.perform([textRequest, classifyRequest])

        let text = textRequest.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
        let labels = classifyRequest.results?
            .filter { $0.confidence > 0.15 }
            .prefix(30)
            .map { "\($0.identifier)" } ?? []
        return (text, labels)
    }

    private func extractContentPreview(from file: URL) async -> String? {
        return await Task.detached(priority: .userInitiated) {
            let ext = file.pathExtension.lowercased()
            if ext == "pdf" {
                guard let pdf = PDFDocument(url: file) else { return "Encrypted or Invalid PDF" }
                var fullText = ""; for i in 0..<min(pdf.pageCount, 10) { if let pageText = pdf.page(at: i)?.string { fullText += pageText + " " } }; return String(fullText.prefix(4000))
            } else if ["txt", "md", "csv", "json"].contains(ext) {
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }; return String(text.prefix(4000))
            } else if ["png", "jpg", "jpeg", "heic", "tiff", "gif"].contains(ext) {
                guard let imageSource = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
                var metaClues = ""
                if ext == "gif" { metaClues += "Type: Animated GIF. " }
                if let dict = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [String: Any] {
                    if let tiff = dict["{TIFF}"] as? [String: Any], let model = tiff["Model"] as? String { metaClues += "Camera: \(model). " }
                    if let exif = dict["{Exif}"] as? [String: Any], let date = exif["DateTimeOriginal"] as? String { metaClues += "Captured: \(date). " }
                    if let w = dict["PixelWidth"] as? Int, let h = dict["PixelHeight"] as? Int { metaClues += "Dimensions: \(w)×\(h). " }
                }
                guard let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else { return nil }
                let pass = Self.visionPass(cgImage)

                var imageDescription = "IMAGE FORENSICS DNA:\n- Meta Clues: \(metaClues)\n"
                if !pass.text.isEmpty { imageDescription += "- OCR Detected Text: \(pass.text)\n" }
                if !pass.labels.isEmpty { imageDescription += "- Visual DNA Labels: \(pass.labels.joined(separator: ", "))\n" }
                return String(imageDescription.prefix(4500))
            } else if ["mp4", "mov", "m4v", "m4a", "mp3", "wav"].contains(ext) {
                let asset = AVURLAsset(url: file); var mediaInfo = "MEDIA METADATA:\n"
                if let duration = try? await asset.load(.duration) {
                    let seconds = CMTimeGetSeconds(duration)
                    if seconds.isFinite, seconds >= 0, seconds < Double(Int.max) { mediaInfo += "- Duration: \(Int(seconds)) seconds\n" }
                }
                let formats = try? await asset.load(.availableMetadataFormats)
                for format in formats ?? [] { if let metadata = try? await asset.loadMetadata(for: format) { for item in metadata { if let common = item.commonKey, Self.namingTags.contains(common), case let key = common.rawValue, let val = try? await item.load(.stringValue) { mediaInfo += "- \(key): \(val)\n" } } } }

                // Videos: look at three frames on this Mac, so the name can say what the video shows.
                // Only the labels and text Vision finds are used; no frame ever leaves the Mac.
                if ["mp4", "mov", "m4v"].contains(ext), let duration = try? await asset.load(.duration) {
                    let total = CMTimeGetSeconds(duration)
                    if total.isFinite, total > 0 {
                        let generator = AVAssetImageGenerator(asset: asset)
                        generator.appliesPreferredTrackTransform = true
                        generator.maximumSize = CGSize(width: 1280, height: 1280)
                        var labels: [String] = []
                        var texts: [String] = []
                        for fraction in [0.2, 0.5, 0.8] {
                            guard let frame = try? await generator.image(at: CMTime(seconds: total * fraction, preferredTimescale: 600)).image else { continue }
                            let pass = Self.visionPass(frame)
                            for label in pass.labels where !labels.contains(label) { labels.append(label) }
                            if !pass.text.isEmpty && !texts.contains(pass.text) { texts.append(pass.text) }
                        }
                        if !texts.isEmpty { mediaInfo += "- OCR Detected Text: \(texts.joined(separator: " | "))\n" }
                        if !labels.isEmpty { mediaInfo += "- Visual DNA Labels: \(labels.prefix(30).joined(separator: ", "))\n" }
                    }
                }
                return String(mediaInfo.prefix(3500))
            }
            // Any other plain text file (README with no extension, .log, .xml, .html, source code): read its start.
            let isText = ext.isEmpty || (UTType(filenameExtension: ext)?.conforms(to: .text) ?? false)
            if isText, let handle = try? FileHandle(forReadingFrom: file) {
                defer { try? handle.close() }
                if let data = try? handle.read(upToCount: 8000), let text = String(data: data, encoding: .utf8),
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return String(text.prefix(4000))
                }
            }
            return "No specific content available for this file type."
        }.value
    }
    
    private var historyPopover: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Recently Renamed").font(.headline).padding(.bottom, 5)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(processedHistory.reversed()) { record in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.summary ?? record.finalURL.lastPathComponent).font(.system(size: 13, weight: .medium))
                            Text(record.originalName).font(.system(size: 11)).foregroundStyle(.secondary).italic(); Divider().padding(.top, 5)
                        }
                    }
                }
            }.frame(height: 300)
            Button("Clear History") { processedHistory = []; showHistory = false }.buttonStyle(.bordered).controlSize(.small)
        }.padding(20).frame(width: 300)
    }
}

/// One file in review: tick to include it, click the new name to change it, click the picture for a big preview.
/// The extension is shown beside the name but not edited, because Apply adds it back itself.
struct ProposedChangeRow: View {
    @Binding var change: ProposedChange
    let nameClash: Bool
    let destination: String
    let destinationPath: String
    let movesToFolder: Bool
    let onPreviewClick: () -> Void

    /// A skipped file fades, but its checkbox stays clear so it is easy to tick again.
    private var dimmed: Double { change.isIncluded ? 1 : 0.45 }

    private var dotExtension: String {
        let ext = change.originalURL.pathExtension
        return ext.isEmpty ? "" : ".\(ext)"
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $change.isIncluded)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .accessibilityLabel("Rename \(change.originalURL.lastPathComponent)")

            Button(action: onPreviewClick) {
                Group {
                    if let image = change.thumbnail {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: change.originalURL.path)).resizable().scaledToFit()
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .opacity(dimmed)
            .help("Preview \(change.originalURL.lastPathComponent)")
            .accessibilityLabel("Preview \(change.originalURL.lastPathComponent)")

            VStack(alignment: .leading, spacing: 3) {
                Text(change.originalURL.lastPathComponent)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 0) {
                    // The hidden copy sizes the field to its text, so the extension sits right after the
                    // name; when space runs out it shrinks and the field scrolls instead of hiding the end.
                    Text(change.proposedName.isEmpty ? "New name" : change.proposedName)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .padding(.trailing, 4)
                        .hidden()
                        .overlay(alignment: .leading) {
                            TextField("New name", text: $change.proposedName)
                                .textFieldStyle(.plain)
                                .font(.system(size: 15, weight: .semibold))
                                .disabled(!change.isIncluded)
                                .accessibilityLabel("New name for \(change.originalURL.lastPathComponent)")
                        }
                        // A long name is cut at the edge instead of running under the extension.
                        .clipped()
                        .help(change.proposedName)
                    Text(dotExtension)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Spacer(minLength: 0)
                }
            }
            .layoutPriority(1)
            .opacity(dimmed)

            Spacer(minLength: 8)

            if let original = change.duplicateOf {
                Label("Copy", systemImage: "doc.on.doc.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.yellow)
                    .fixedSize()
                    .help("Exact copy of \(original). Untick it to leave it as it is.")
                    .accessibilityLabel("Exact copy of \(original)")
            }
            if nameClash {
                Image(systemName: "equal.circle.fill")
                    .foregroundStyle(.yellow)
                    .help("Another file gets this same name in this folder. Apply adds (1). Change one name to keep them apart.")
                    .accessibilityLabel("Same new name as another file")
            }
            if let reason = change.fallbackReason {
                Image(systemName: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .help(reason)
                    .accessibilityLabel("Not named by the AI. \(reason)")
            }

            if movesToFolder {
                Label(destination, systemImage: "folder")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.12), in: Capsule())
                    .fixedSize()
                    .opacity(dimmed)
                    .help("Moves into \(destinationPath)")
                    .accessibilityLabel("Moves into \(destinationPath)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.1), lineWidth: 1))
    }
}

struct VisualEffectView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView { let view = NSVisualEffectView(); view.blendingMode = .behindWindow; view.state = .active; view.material = .underWindowBackground; return view }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

#Preview { ContentView() }
