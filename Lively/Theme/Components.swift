//
//  Components.swift
//  Lively
//
//  Shared actions, inspectors, sliders and navigation for the editor.

import SwiftUI

// MARK: - FlatPrimaryButtonStyle

/// Solid accent-filled button for the primary action on a screen.
/// White rounded-semibold label, flat corner radius, and a subtle
/// pressed state (0.96 scale + slight dim). Stretches to fill the
/// available width so it reads as a full-width call to action.
struct FlatPrimaryButtonStyle: ButtonStyle {

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(.white)
            .padding(.vertical, FlatTheme.spacing)
            .padding(.horizontal, FlatTheme.padding)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: FlatTheme.cornerRadius, style: .continuous)
                    .fill(FlatTheme.action)
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - FlatSecondaryButtonStyle

/// Quiet companion to the primary style: secondary-surface fill, ink
/// label, and a hairline border. Same pressed behavior so the two styles
/// feel like one family.
struct FlatSecondaryButtonStyle: ButtonStyle {

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(FlatTheme.ink)
            .padding(.vertical, FlatTheme.spacing)
            .padding(.horizontal, FlatTheme.padding)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: FlatTheme.cornerRadius, style: .continuous)
                    .fill(FlatTheme.surfaceSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: FlatTheme.cornerRadius, style: .continuous)
                    .strokeBorder(FlatTheme.hairline, lineWidth: FlatTheme.hairlineWidth)
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - FlatIconButton

/// A 36-point circular icon button used for toolbar-style controls
/// (close, play/pause, delete). Secondary-surface fill, ink glyph,
/// hairline ring, and the standard pressed state. The `label` argument
/// doubles as the accessibility label since the button shows no text.
struct FlatIconButton: View {
    private let systemName: String
    private let label: String
    private let action: () -> Void

    init(systemName: String, label: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(FlatTheme.ink)
                .frame(width: FlatTheme.hit - 4, height: FlatTheme.hit - 4)
                .background(Circle().fill(FlatTheme.surfaceSecondary))
                .overlay(
                    Circle()
                        .strokeBorder(FlatTheme.hairline, lineWidth: FlatTheme.hairlineWidth)
                )
        }
        .buttonStyle(FlatIconPressStyle())
        .frame(width: FlatTheme.hit, height: FlatTheme.hit)
        .contentShape(Rectangle())
        .accessibilityLabel(Text(LocalizedStringKey(label)))
    }
}

/// Internal press style shared by icon buttons: scale + dim, no other chrome.
private struct FlatIconPressStyle: ButtonStyle {

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - PanelContainer

/// The chrome around every tool panel: a flexible surface with a
/// hairline top edge separating it from the canvas above. Content gets the
/// standard padding and fills the panel from the top.
struct PanelContainer<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(FlatTheme.hairline)
                .frame(height: FlatTheme.hairlineWidth)
            content
                .padding(FlatTheme.padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
        .background(FlatTheme.surface)
    }
}

// MARK: - SectionHeader

/// Uppercase tracked section title used inside panels.
struct SectionHeader: View {
    private let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(LocalizedStringKey(title)).textCase(.uppercase)
            .font(FlatTheme.headerFont())
            .kerning(1.1)
            .foregroundStyle(FlatTheme.inkSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - FlatSlider

/// A one-row labeled slider: label on the left, accent-tinted track in the
/// middle, and a right-aligned value readout in monospaced digits. The value
/// is rendered through the optional `format` closure, or to one decimal
/// place by default. Double-tapping the label snaps the value back to
/// `defaultValue`.
struct FlatSlider: View {
    @Environment(EditorViewModel.self) private var model
    private let label: String
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let defaultValue: Double
    private let format: ((Double) -> String)?

    init(label: String,
         value: Binding<Double>,
         range: ClosedRange<Double> = -1...1,
         defaultValue: Double = 0,
         format: ((Double) -> String)? = nil) {
        self.label = label
        self._value = value
        self.range = range
        self.defaultValue = defaultValue
        self.format = format
    }

    var body: some View {
        HStack(spacing: FlatTheme.spacingTight) {
            Text(LocalizedStringKey(label))
                .font(FlatTheme.labelFont())
                .foregroundStyle(FlatTheme.ink)
                .lineLimit(1)
                .frame(minWidth: 68, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { resetToDefault() }
                .accessibilityHidden(true)

            Slider(value: $value, in: range, onEditingChanged: model.group)
                .tint(FlatTheme.accent)
                .accessibilityLabel(Text(LocalizedStringKey(label)))
                .accessibilityValue(formattedValue)

            Text(formattedValue)
                .font(FlatTheme.timecodeFont())
                .foregroundStyle(FlatTheme.inkSecondary)
                .lineLimit(1)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Reset \(Text(LocalizedStringKey(label)))") { resetToDefault() }
    }

    private var formattedValue: String {
        if let format {
            return format(value)
        }
        return String(format: "%.1f", value)
    }

    private func resetToDefault() {
        withAnimation(.easeOut(duration: 0.2)) {
            value = defaultValue
        }
    }
}

// MARK: - Tool tray

/// The tool tray stays below the scrolled content.
struct ToolTabBar: View {
    @Binding private var selection: EditorTool

    init(selection: Binding<EditorTool>) {
        self._selection = selection
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(FlatTheme.hairline)
                .frame(height: FlatTheme.hairlineWidth)
            HStack(spacing: 0) {
                ForEach(EditorTool.allCases) { tool in
                    tab(for: tool)
                }
            }
            .padding(.horizontal, FlatTheme.spacingTight)
            .padding(.top, FlatTheme.spacingTight)
            .padding(.bottom, FlatTheme.spacingTight)
        }
        .background(FlatTheme.surface)
    }

    private func tab(for tool: EditorTool) -> some View {
        let isSelected = tool == selection
        return Button {
            selection = tool
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tool.icon)
                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                Text(LocalizedStringKey(tool.title))
                    .font(FlatTheme.captionFont())
            }
            .foregroundStyle(isSelected ? FlatTheme.accent : FlatTheme.inkSecondary)
            .frame(minHeight: FlatTheme.hit)
            .frame(maxWidth: .infinity)
            .background(isSelected ? FlatTheme.accent.opacity(0.10) : .clear,
                        in: RoundedRectangle(cornerRadius: FlatTheme.chipRadius))
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(tool.title)))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}
