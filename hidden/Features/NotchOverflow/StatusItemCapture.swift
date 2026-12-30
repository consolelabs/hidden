//
//  StatusItemCapture.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import ApplicationServices
import CoreGraphics
import ScreenCaptureKit

/// An item's AX frame is in global, top-left display coordinates, like the
/// window list. Capture only the one window that holds the item. An item with
/// none, or with several, gets no picture: another window must never stand in.
@available(macOS 14.0, *)
enum StatusItemCapture {
    struct Target {
        let pid: pid_t
        let frame: CGRect
    }

    enum Failure: Error {
        case permissionRequired
        case captureFailed
    }

    // On macOS 26 Control Center owns the window of every app's item.
    private static let hostBundleIdentifier = "com.apple.controlcenter"

    private static func shareableContent() async throws -> SCShareableContent {
        guard CGPreflightScreenCaptureAccess() else { throw Failure.permissionRequired }
        do {
            return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            throw Failure.captureFailed
        }
    }

    private static func picture(of target: Target, content: SCShareableContent) async -> StatusItemPicture? {
        let statusLayer = Int(CGWindowLevelForKey(.statusWindow))
        let hosts = content.windows.filter {
            $0.windowLayer == statusLayer && $0.frame.width <= 1024 && $0.frame.height <= 128
                && ItemWindows.isHost($0.frame, of: target.frame)
        }
        let own = hosts.filter { $0.owningApplication?.processID == target.pid }
        let shared = hosts.filter { $0.owningApplication?.bundleIdentifier == hostBundleIdentifier }
        let matches = own.isEmpty ? shared : own
        guard matches.count == 1, let picture = await picture(of: matches[0]) else { return nil }
        return picture.icon(at: target.frame)
    }

    /// A whole window on a transparent background.
    private static func picture(of window: SCWindow) async -> MenuBarPicture? {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = max(1, Int(window.frame.width * CGFloat(filter.pointPixelScale)))
        config.height = max(1, Int(window.frame.height * CGFloat(filter.pointPixelScale)))
        config.showsCursor = false
        config.backgroundColor = .clear
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        return MenuBarPicture(image: image, frame: window.frame)
    }

    /// The windows MenuBarAgent draws one menu bar in, icons on a transparent
    /// background (macOS 27). A display has one per Space, all at the same frame,
    /// and the window list does not say which is in use (27.0: none is "on screen").
    static func menuBarPictures(agentPID: pid_t, bar: CGRect) async throws -> [MenuBarPicture] {
        let content = try await shareableContent()
        // The menu bar's own layer, one below the status windows of older systems.
        let layer = Int(CGWindowLevelForKey(.mainMenuWindow))
        let point = CGPoint(x: bar.midX, y: bar.midY)
        var pictures: [MenuBarPicture] = []
        for window in content.windows where window.owningApplication?.processID == agentPID
            && window.windowLayer == layer && window.frame.contains(point) && window.frame.height <= 128 {
            if let picture = await picture(of: window) { pictures.append(picture) }
        }
        return pictures
    }

    /// One inventory per panel refresh; retain placeholders for individual failures.
    static func pictures(for targets: [Target]) async throws -> [StatusItemPicture?] {
        guard !targets.isEmpty else { return [] }
        let content = try await shareableContent()
        var result: [StatusItemPicture?] = []
        for target in targets {
            try Task.checkCancellation()
            result.append(await picture(of: target, content: content))
        }
        try Task.checkCancellation()
        return result
    }
}

/// One picture of a whole menu bar and where that bar is, in the global top-left
/// coordinates Accessibility uses.
struct MenuBarPicture {
    let image: CGImage
    let frame: CGRect

    /// The items cut out of the picture that shows the most of them. In another
    /// Space's bar a wider app menu can leave « or nothing where an item is here.
    static func icons(at items: [CGRect], in pictures: [MenuBarPicture]) -> [StatusItemPicture?] {
        let cuts = pictures.map { picture in items.map(picture.icon(at:)) }
        return cuts.max { $0.compactMap { $0 }.count < $1.compactMap { $0 }.count } ?? items.map { _ in nil }
    }

    /// One item cut out, copied so the whole strip is not kept alive. Nil when
    /// the picture shows nothing there.
    func icon(at item: CGRect) -> StatusItemPicture? {
        guard frame.width > 0, frame.contains(CGPoint(x: item.midX, y: item.midY)) else { return nil }
        let scale = CGFloat(image.width) / frame.width
        let area = item.intersection(frame).offsetBy(dx: -frame.minX, dy: -frame.minY)
        let pixels = CGRect(x: area.minX * scale, y: area.minY * scale,
                            width: area.width * scale, height: area.height * scale).integral
        guard let part = image.cropping(to: pixels),
              let context = CGContext(data: nil, width: part.width, height: part.height, bitsPerComponent: 8,
                                      bytesPerRow: part.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        let bytes = data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * part.height)
        var isBlank = true
        var isMonochrome = true
        for y in 0..<part.height {
            for x in 0..<part.width {
                let pixel = bytes + y * context.bytesPerRow + x * 4
                guard pixel[3] > Self.faint else { continue }
                isBlank = false
                let channels = [pixel[0], pixel[1], pixel[2]]
                if channels.max()! - channels.min()! > Self.colorful { isMonochrome = false }
            }
        }
        guard !isBlank, let copy = context.makeImage() else { return nil }
        return StatusItemPicture(image: copy, scale: scale, isMonochrome: isMonochrome)
    }

    // Antialiasing leaves almost clear pixels, and color matching almost gray ones.
    private static let faint: UInt8 = 16
    private static let colorful: UInt8 = 24
}

struct StatusItemPicture {
    let image: CGImage
    let scale: CGFloat
    /// One color with transparency, so it can be drawn in the panel's own color.
    let isMonochrome: Bool

    var nsImage: NSImage {
        let picture = NSImage(cgImage: image, size: NSSize(width: CGFloat(image.width) / scale,
                                                           height: CGFloat(image.height) / scale))
        picture.isTemplate = isMonochrome
        return picture
    }
}

/// Pictures of items taken while macOS drew them. An item that did not fit is not
/// drawn anywhere, so its last picture stands in; an item never seen has none.
/// Kept in memory only, for as long as the item's app runs. Main thread only.
struct StatusItemPictureCache<Key: Hashable> {
    private struct Entry {
        let picture: StatusItemPicture
        let isDark: Bool
        let pid: pid_t
    }
    private var entries: [Key: Entry] = [:]

    var count: Int { entries.count }

    mutating func store(_ picture: StatusItemPicture, for key: Key, pid: pid_t, isDark: Bool) {
        entries[key] = Entry(picture: picture, isDark: isDark, pid: pid)
    }

    /// A colored picture may hold text in the bar's own white or black, so it only
    /// stands in on a bar of the same appearance.
    func picture(for key: Key, isDark: Bool) -> StatusItemPicture? {
        guard let entry = entries[key], entry.picture.isMonochrome || entry.isDark == isDark else { return nil }
        return entry.picture
    }

    mutating func keepOnly(pids: Set<pid_t>) {
        entries = entries.filter { pids.contains($0.value.pid) }
    }

    mutating func removeAll() { entries.removeAll() }
}

/// An Accessibility element as a dictionary key. Two reads of one item compare equal.
struct ElementKey: Hashable {
    let element: AXUIElement

    static func == (a: ElementKey, b: ElementKey) -> Bool { CFEqual(a.element, b.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
}
