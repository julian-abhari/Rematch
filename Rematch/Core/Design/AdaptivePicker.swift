//
//  AdaptivePicker.swift
//  Rematch
//
//  System segmented controls don't scale with Dynamic Type; at accessibility sizes they become
//  unreadably small, so fall back to a menu picker there.
//

import SwiftUI

private struct AdaptiveSegmented: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View {
        if typeSize.isAccessibilitySize {
            content.pickerStyle(.menu).frame(minHeight: 44)
        } else {
            content.pickerStyle(.segmented)
        }
    }
}

extension View {
    /// `.pickerStyle(.segmented)` that becomes a menu at accessibility text sizes.
    func adaptiveSegmentedStyle() -> some View { modifier(AdaptiveSegmented()) }
}
