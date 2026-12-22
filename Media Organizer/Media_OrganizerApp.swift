//
//  Media_OrganizerApp.swift
//  Media Organizer
//
//  Icon comes entirely from AppIcon.icon (Icon Composer format with SVG layers).
//  macOS handles ALL appearance variants natively — Light, Dark, Tinted, Clear —
//  including syncing with the user's chosen tint color in System Settings.
//  The one runtime touch is the Dock photo (DockPhotoIcon.swift), which swaps only the photo for the
//  time of day on top of the system's own render.
//

import SwiftUI
import AppKit
@preconcurrency import UserNotifications

/// Lets the "finished" notification show as a banner even while the app is frontmost.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner]
    }
}

@main
struct Media_OrganizerApp: App {
    private static let notificationPresenter = NotificationPresenter()

    init() {
        UNUserNotificationCenter.current().delegate = Self.notificationPresenter
        // The Dock photo follows the time of day (DockPhotoIcon.swift). Redraw after a light or dark switch,
        // once the system has updated its own icon render, and every 5 minutes so the photo fades through the day.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                DockPhotoIcon.refresh()
            }
        }
        Task { @MainActor in
            while !Task.isCancelled {
                DockPhotoIcon.refresh()
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .edgesIgnoringSafeArea(.top)
        }
        .windowStyle(.hiddenTitleBar)

        Settings {
            MediaOrganizerSettingsView()
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose Files…") { NotificationCenter.default.post(name: .chooseFilesRequested, object: nil) }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .help) {
                Button("Report a Problem…") { NSWorkspace.shared.open(AppInfo.reportProblemURL) }
                Button("Media Organizer on GitHub") { NSWorkspace.shared.open(AppInfo.repository) }
            }
            CommandGroup(replacing: .appInfo) {
                Button("About Media Organizer") {
                    NSApplication.shared.orderFrontStandardAboutPanel(
                        options: [
                            NSApplication.AboutPanelOptionKey.applicationName: "Media Organizer",
                            NSApplication.AboutPanelOptionKey.version: "Alpha \(AppInfo.version)",
                            NSApplication.AboutPanelOptionKey.credits: NSAttributedString(
                                string: "Created by Xavier Scott\n\nOrganize your messy media and documents using intelligent, on-device Artificial Intelligence.",
                                attributes: [.font: NSFont.systemFont(ofSize: 12)]
                            )
                        ]
                    )
                }
            }
        }
    }
}

extension Notification.Name {
    /// File > Choose Files… (Command O) asks the main window to open its file chooser.
    static let chooseFilesRequested = Notification.Name("chooseFilesRequested")
}
