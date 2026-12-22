//
//  DockPhotoIcon.swift
//  Media Organizer
//
//  Changes the photo on the Dock icon with the time of day where you are, fading between sunrise, day,
//  golden hour, dusk and night by where the sun really is for your time zone (SkyAstronomy.swift). The rest of
//  the icon (glass cards, dots, plate) is the system's own render of AppIcon.icon, so only the photo
//  changes. Clear and Tinted styles are left to the system. Off when the Settings toggle is off.
//

import AppKit

enum DockPhotoIcon {
    /// The time of day photos, one image set each in Assets.xcassets ("DockPhoto-" plus the raw value).
    enum Scene: String, CaseIterable {
        case sunrise, day, golden, dusk, night
    }

    static let enabledKey = "dockPhotoFollowsDay"
    /// Testing aid: a time (seconds since 1970) to show instead of now.
    static let dateOverrideKey = "dockPhotoDateOverride"

    /// How much of the system's 1024 point render the Icon Composer canvas covers (measured against NSWorkspace).
    private static let gridFit: CGFloat = 824.0 / 1024

    /// One step of the day: the photo shown in full when the sun is at this height.
    private struct Stop { let altitude: Double, scene: Scene }
    /// Morning runs night, sunrise, day; evening runs day, golden hour, dusk, night. Between two stops the
    /// photos fade into each other by the sun's height, so the change is gradual.
    private static let morning = [Stop(altitude: -12, scene: .night), Stop(altitude: 1, scene: .sunrise),
                                  Stop(altitude: 14, scene: .day)]
    private static let evening = [Stop(altitude: -11, scene: .night), Stop(altitude: -3, scene: .dusk),
                                  Stop(altitude: 6, scene: .golden), Stop(altitude: 15, scene: .day)]

    /// Two photos and how far the second has faded in over the first (0 to 1).
    struct Mix { let from: Scene, to: Scene, amount: Double }

    /// The two photos for a moment and how far the second has faded in (0 to 1), from the sun's height for
    /// the time zone's main city. Morning and evening are told apart by whether the sun is climbing.
    static func mix(at date: Date, zone: TimeZone = .current) -> Mix {
        let place = SkyAstronomy.place(for: zone)
        let now = SkyAstronomy.sun(at: date, latitude: place.latitude, longitude: place.longitude).altitude
        let later = SkyAstronomy.sun(at: date.addingTimeInterval(1_200), latitude: place.latitude,
                                     longitude: place.longitude).altitude
        let stops = later > now ? morning : evening
        guard let first = stops.first, let last = stops.last else { return Mix(from: .day, to: .day, amount: 0) }
        if now <= first.altitude { return Mix(from: first.scene, to: first.scene, amount: 0) }
        for (low, high) in zip(stops, stops.dropFirst()) where now <= high.altitude {
            let amount = (now - low.altitude) / (high.altitude - low.altitude)
            return Mix(from: low.scene, to: high.scene, amount: amount * amount * (3 - 2 * amount))
        }
        return Mix(from: last.scene, to: last.scene, amount: 0)
    }

    private static func isPlainStyle() -> Bool {
        let theme = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? ""
        return !theme.hasPrefix("Clear") && !theme.hasPrefix("Tinted")
    }

    /// The system's render with the photo drawn over its own photo, or nil to keep the system icon. Also nil
    /// when the render is not this icon (macOS can hand back an older cached icon for a while after an
    /// update), so the photo is never pasted over a picture it does not fit.
    static func image(from: Scene, to: Scene, amount: Double, base: NSImage) -> NSImage? {
        guard isPlainStyle(), let first = NSImage(named: "DockPhoto-" + from.rawValue),
              let second = NSImage(named: "DockPhoto-" + to.rawValue),
              let baseRep = bitmap({ base.draw(in: full) }), renderIsCurrent(baseRep),
              let rep = bitmap({
                  base.draw(in: full)
                  first.draw(in: photoRect)
                  if amount > 0.01 {
                      second.draw(in: photoRect, from: .zero, operation: .sourceOver, fraction: min(amount, 1))
                  }
              }) else { return nil }
        let result = NSImage(size: full.size)
        result.addRepresentation(rep)
        return result
    }

    private static let full = NSRect(x: 0, y: 0, width: 1024, height: 1024)
    private static var photoRect: NSRect {
        let side = 1024 * gridFit
        return NSRect(x: (1024 - side) / 2, y: (1024 - side) / 2, width: side, height: side)
    }

    /// A 1024 pixel bitmap of whatever the closure draws.
    private static func bitmap(_ draw: () -> Void) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// Whether the system's render shows this icon: its photo has to match the day photo (light) or the
    /// night photo (dark) closely, sampled on a grid inside the photo.
    static func renderIsCurrent(_ baseRep: NSBitmapImageRep) -> Bool {
        let checks: [Scene] = [.day, .night]
        return checks.contains { scene in
            guard let card = NSImage(named: "DockPhoto-" + scene.rawValue),
                  let cardRep = bitmap({ card.draw(in: photoRect) }) else { return false }
            return photoDifference(baseRep, cardRep) < matchLimit
        }
    }

    /// Average color difference (0 to 3) where the photo is fully opaque.
    static let matchLimit = 0.25
    static func photoDifference(_ base: NSBitmapImageRep, _ card: NSBitmapImageRep) -> Double {
        var total = 0.0, count = 0
        for y in stride(from: 0, to: 1024, by: 12) {
            for x in stride(from: 0, to: 1024, by: 12) {
                guard let c = card.colorAt(x: x, y: y), c.alphaComponent > 0.99,
                      let b = base.colorAt(x: x, y: y) else { continue }
                total += abs(b.redComponent - c.redComponent) + abs(b.greenComponent - c.greenComponent)
                    + abs(b.blueComponent - c.blueComponent)
                count += 1
            }
        }
        return count > 200 ? total / Double(count) : 3
    }

    /// Redraws the Dock icon for now, or puts the system icon back when the toggle is off.
    @MainActor static func refresh() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: enabledKey) as? Bool ?? true else {
            NSApp.applicationIconImage = nil
            return
        }
        let date = (defaults.object(forKey: dateOverrideKey) as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date()
        let base = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        let now = mix(at: date)
        NSApp.applicationIconImage = image(from: now.from, to: now.to, amount: now.amount, base: base)
    }
}
