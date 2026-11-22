//
//  AppFont.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import ObjectiveC

/// Routes AppKit's system/menu/label fonts through Anthropic Sans Tsanger when
/// that family is installed; otherwise leaves the original system fonts alone.
enum AppFont {
    static let familyName = "Anthropic Sans Tsanger"

    private static var didInstall = false

    /// Swizzle NSFont factory methods. Call once before any UI is built.
    static func install() {
        guard !didInstall else { return }
        didInstall = true
        guard isAvailable else { return }

        let fontClass: AnyClass = NSFont.self
        swapClassMethod(fontClass, #selector(NSFont.systemFont(ofSize:)), #selector(NSFont.hb_systemFont(ofSize:)))
        swapClassMethod(fontClass, #selector(NSFont.systemFont(ofSize:weight:)), #selector(NSFont.hb_systemFont(ofSize:weight:)))
        swapClassMethod(fontClass, #selector(NSFont.boldSystemFont(ofSize:)), #selector(NSFont.hb_boldSystemFont(ofSize:)))
        swapClassMethod(fontClass, #selector(NSFont.menuFont(ofSize:)), #selector(NSFont.hb_menuFont(ofSize:)))
        swapClassMethod(fontClass, #selector(NSFont.menuBarFont(ofSize:)), #selector(NSFont.hb_menuBarFont(ofSize:)))
        swapClassMethod(fontClass, #selector(NSFont.labelFont(ofSize:)), #selector(NSFont.hb_labelFont(ofSize:)))
        swapClassMethod(fontClass, #selector(NSFont.messageFont(ofSize:)), #selector(NSFont.hb_messageFont(ofSize:)))
        swapClassMethod(fontClass, #selector(NSFont.titleBarFont(ofSize:)), #selector(NSFont.hb_titleBarFont(ofSize:)))
    }

    static var isAvailable: Bool {
        NSFontManager.shared.availableFontFamilies.contains(familyName)
    }

    static func font(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        install()
        if let font = NSFontManager.shared.font(withFamily: familyName, traits: [], weight: managerWeight(for: weight), size: size) {
            return font
        }
        // After a successful install(), hb_* selectors hold the original AppKit implementations.
        if didInstall && isAvailable {
            return NSFont.hb_systemFont(ofSize: size, weight: weight.rawValue)
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func bold(ofSize size: CGFloat) -> NSFont {
        font(ofSize: size, weight: .bold)
    }

    /// NSFontManager weight scale is 0…15.
    static func managerWeight(for weight: NSFont.Weight) -> Int {
        switch weight {
        case ...NSFont.Weight.light: return 3
        case ...NSFont.Weight.regular: return 5
        case ...NSFont.Weight.medium: return 6
        case ...NSFont.Weight.semibold: return 8
        case ...NSFont.Weight.bold: return 9
        default: return 11
        }
    }

    private static func swapClassMethod(_ cls: AnyClass, _ original: Selector, _ replacement: Selector) {
        guard
            let originalMethod = class_getClassMethod(cls, original),
            let replacementMethod = class_getClassMethod(cls, replacement)
        else { return }
        method_exchangeImplementations(originalMethod, replacementMethod)
    }
}

extension NSFont {
    @objc class func hb_systemFont(ofSize size: CGFloat) -> NSFont {
        AppFont.font(ofSize: size, weight: .regular)
    }

    @objc class func hb_systemFont(ofSize size: CGFloat, weight: CGFloat) -> NSFont {
        AppFont.font(ofSize: size, weight: NSFont.Weight(rawValue: weight))
    }

    @objc class func hb_boldSystemFont(ofSize size: CGFloat) -> NSFont {
        AppFont.font(ofSize: size, weight: .bold)
    }

    @objc class func hb_menuFont(ofSize size: CGFloat) -> NSFont {
        AppFont.font(ofSize: size > 0 ? size : NSFont.systemFontSize, weight: .regular)
    }

    @objc class func hb_menuBarFont(ofSize size: CGFloat) -> NSFont {
        AppFont.font(ofSize: size > 0 ? size : NSFont.systemFontSize, weight: .regular)
    }

    @objc class func hb_labelFont(ofSize size: CGFloat) -> NSFont {
        AppFont.font(ofSize: size, weight: .regular)
    }

    @objc class func hb_messageFont(ofSize size: CGFloat) -> NSFont {
        AppFont.font(ofSize: size, weight: .regular)
    }

    @objc class func hb_titleBarFont(ofSize size: CGFloat) -> NSFont {
        AppFont.font(ofSize: size, weight: .regular)
    }
}
