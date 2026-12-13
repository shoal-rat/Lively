//
//  FlatTheme.swift
//  Lively
//
//  Light and dark surfaces, controls and type shared by the home screen and editor.

import SwiftUI
import UIKit

enum FlatTheme {

    // MARK: Palette

    /// Coral — primary accent, used for selection, primary buttons, the record dot.
    static let action = Color(hex: 0xBF442F)
    static let accent = Color(light: action, dark: Color(hex: 0xFF9981))
    static let inset: CGFloat = 20
    static let hit: CGFloat = 44
    static let small: CGFloat = 6
    static let heroRadius: CGFloat = 26
    static let wordmark = Font.system(size: 26, weight: .bold, design: .rounded)
    static let display = Font.system(.largeTitle, design: .serif).weight(.medium)
    static let eyebrow = Font.system(.caption2, design: .monospaced).weight(.semibold)
    static let icon = Font.system(size: 17, weight: .semibold)
    static let bigIcon = Font.system(size: 23, weight: .medium)
    static let button = Font.system(.body, design: .rounded).weight(.semibold)
    /// Amber — secondary accent, used for the Live badge and waveforms.
    static let amber = Color(hex: 0xFFCC76)
    /// Ocean blue — tertiary accent, used for audio elements and links.
    static let ocean = Color(hex: 0x4777AD)
    /// Mint — success states and export confirmation.
    static let mint = Color(hex: 0x29866E)

    /// App background.
    static let background = Color(light: Color(hex: 0xFAF8F3), dark: Color(hex: 0x11151A))
    /// Cards, panels, sheets.
    static let surface = Color(light: .white, dark: Color(hex: 0x1A1D24))
    /// Nested surfaces: wells, thumbnails, slider tracks.
    static let surfaceSecondary = Color(light: Color(hex: 0xF2F0EB), dark: Color(hex: 0x252A33))
    /// Primary text.
    static let ink = Color(light: Color(hex: 0x222923), dark: Color(hex: 0xF2F4F8))
    /// Secondary text and inactive icons.
    static let inkSecondary = Color(light: Color(hex: 0x686B64), dark: Color(hex: 0x9AA1AD))
    /// Hairline separators and flat borders.
    static let hairline = Color(light: Color(hex: 0xE5E1DA), dark: Color(hex: 0x2E333D))
    /// The preview canvas behind the photo (always near-black for contrast).
    static let canvas = Color(light: Color(hex: 0x14161A), dark: Color(hex: 0x0A0C0F))

    // MARK: Metrics

    /// Corner radius for cards and buttons.
    static let cornerRadius: CGFloat = 14
    /// Corner radius for small chips and thumbnails.
    static let chipRadius: CGFloat = 10
    /// Standard content padding.
    static let padding: CGFloat = 16
    /// Tight spacing inside grouped controls.
    static let spacingTight: CGFloat = 8
    /// Standard vertical rhythm.
    static let spacing: CGFloat = 12
    /// Height of the tool panel above the tool tab bar.
    static let panelHeight: CGFloat = 248
    /// Hairline width for flat borders.
    static let hairlineWidth: CGFloat = 1

    // MARK: Typography

    /// Large screen titles.
    static func titleFont() -> Font { .system(.title2, design: .rounded).weight(.bold) }
    /// Panel section headers.
    static func headerFont() -> Font { .system(.subheadline, design: .rounded).weight(.semibold) }
    /// Control labels.
    static func labelFont() -> Font { .system(.footnote, design: .rounded).weight(.medium) }
    /// Small captions (filter names, timestamps).
    static func captionFont() -> Font { .system(.caption2, design: .rounded).weight(.medium) }
    /// Monospaced digits for time readouts.
    static func timecodeFont() -> Font { .system(.caption, design: .monospaced).weight(.medium) }
}

// MARK: - Timecode formatting

extension TimeInterval {
    /// Hundredths distinguish adjacent frames even when playback is slowed to half speed.
    var coverTimecode: String {
        let ticks = Int((max(0, self) * 100).rounded())
        return String(format: "%d:%02d.%02d", ticks / 6000, ticks / 100 % 60, ticks % 100)
    }

    /// Compact duration used for transport and audio controls.
    var livelyTimecode: String {
        let totalTenths = Int((max(0, self) * 10).rounded())
        let minutes = totalTenths / 600
        let seconds = (totalTenths / 10) % 60
        let tenths = totalTenths % 10
        return String(format: "%d:%02d.%d", minutes, seconds, tenths)
    }
}

// MARK: - Color helpers

extension Color {
    /// Flat color from a 0xRRGGBB literal.
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }

    /// Dynamic color that adapts to light/dark appearance.
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
}
