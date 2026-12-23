//
//  AvatarEditorView.swift
//  Rematch
//
//  The avatar editor body, shared by onboarding (AvatarStepView) and Me (AvatarEditorSheet):
//  live preview you can dress with gestures, dino picker, wearable grid, any-emoji field.
//
//  Gestures on a wearable: drag = move, pinch = resize, twist = rotate. Everything also has a button
//  (selected-wearable bar) and a VoiceOver custom action, so no gesture is required.
//

import SwiftUI

struct AvatarEditorView: View {
    @Binding var config: AvatarConfig
    var name: String?
    var id: String?

    @State private var selectedID: String?
    @State private var customText = ""
    @State private var customError: String?
    @FocusState private var customFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    private enum Tab: String, CaseIterable { case wearables = "Wearables", colors = "Colors" }
    @State private var tab: Tab = .wearables

    private var dino: DinoOption? { DinoCatalog.option(for: config.dino) }
    private var selected: AvatarAccessory? { config.accessories.first { $0.id == selectedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AvatarCanvas(config: $config, selectedID: $selectedID, name: name, id: colorSeed)
                .frame(maxWidth: .infinity)

            selectionBar

            section("Character") { dinoPicker }

            Picker("Customize", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            switch tab {
            case .wearables:
                section("Wearables", trailing: "\(config.accessories.count) of \(AvatarConfig.maxAccessories)") {
                    VStack(alignment: .leading, spacing: 14) {
                        wearableGrid
                        customEmojiField
                        if !config.canAddAccessory {
                            Text("That's the limit. Remove a wearable to add another.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            case .colors:
                section("Background") { backgroundGrid }
                section("Outline") {
                    Picker("Outline color", selection: $config.blackLines) {
                        Text("White").tag(false)
                        Text("Black").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
        #if DEBUG
        .onAppear { if DebugLaunch.has("-avatarColors") { tab = .colors } }
        #endif
    }

    // MARK: Colors

    /// One seed for the preview, thumbnails and swatches, so the automatic color matches everywhere.
    private var colorSeed: String { id ?? name ?? "avatar" }

    private var backgroundGrid: some View {
        let seed = colorSeed
        let current = config.background ?? AvatarPalette.index(for: seed)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 10)], spacing: 10) {
            ForEach(AvatarPalette.choices.indices, id: \.self) { i in
                Button {
                    config.background = i
                    Haptics.selection()
                } label: {
                    Circle()
                        .fill(AvatarPalette.gradient(i, seed: seed))
                        .frame(width: 40, height: 40)
                        .padding(4)
                        .overlay { Circle().strokeBorder(i == current ? Color.primary : Color.clear, lineWidth: 2) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(AvatarPalette.choiceNames[i]) background")
                .accessibilityAddTraits(i == current ? [.isSelected, .isButton] : .isButton)
            }
        }
    }

    // MARK: Selected wearable controls (also the non-gesture way to edit)

    @ViewBuilder private var selectionBar: some View {
        if let a = selected {
            VStack(spacing: 10) {
                Text("Editing \(a.emoji) \(WearableCatalog.name(for: a.emoji))")
                    .font(.subheadline.weight(.semibold))
                HStack(spacing: 8) {
                    barButton("minus.magnifyingglass", "Smaller") { edit(a.id) { $0.scale *= 0.9 } }
                    barButton("plus.magnifyingglass", "Larger") { edit(a.id) { $0.scale *= 1.1 } }
                    barButton("rotate.left", "Rotate left") { edit(a.id) { $0.rotation -= 15 } }
                    barButton("rotate.right", "Rotate right") { edit(a.id) { $0.rotation += 15 } }
                    barButton("trash", "Remove", tint: Brand.error) { remove(a.id) }
                }
                HStack(spacing: 8) {
                    barButton("arrow.left", "Move left") { edit(a.id) { $0.x -= 0.04 } }
                    barButton("arrow.up", "Move up") { edit(a.id) { $0.y -= 0.04 } }
                    barButton("arrow.down", "Move down") { edit(a.id) { $0.y += 0.04 } }
                    barButton("arrow.right", "Move right") { edit(a.id) { $0.x += 0.04 } }
                    barButton("checkmark", "Done") { selectedID = nil }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .transition(.opacity)
        } else {
            Text(config.accessories.isEmpty
                 ? "Tap a wearable below to add it, then drag, pinch and twist it into place."
                 : "Tap a wearable on your avatar to move, resize, rotate or remove it.")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
        }
    }

    private func barButton(_ symbol: String, _ label: String, tint: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Dino picker

    private var dinoPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(DinoCatalog.all) { option in
                    let isOn = option.key == config.dino
                    Button {
                        config.dino = option.key
                        Haptics.selection()
                    } label: {
                        VStack(spacing: 6) {
                            AvatarView(config: AvatarConfig(dino: option.key, background: config.background, blackLines: config.blackLines),
                                       size: 60, id: colorSeed)
                            Text(option.name).font(.footnote.weight(.semibold)).foregroundStyle(.primary)
                        }
                        .padding(8)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(isOn ? Brand.violet.opacity(0.14) : Color.clear)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(isOn ? Brand.violet : Color.clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.name)
                    .accessibilityAddTraits(isOn ? [.isSelected, .isButton] : .isButton)
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 2)
        }
    }

    // MARK: Wearables

    private var wearableGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 64 : 52), spacing: 8)], spacing: 8) {
            ForEach(WearableCatalog.all) { w in
                Button { add(w.emoji) } label: {
                    Text(w.emoji)
                        .font(.system(size: 28))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!config.canAddAccessory)
                .opacity(config.canAddAccessory ? 1 : 0.4)
                .accessibilityLabel("Add \(w.name)")
            }
        }
    }

    private var customEmojiField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Or any emoji").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .textCase(.uppercase).tracking(0.6)
            HStack(spacing: 10) {
                TextField("Type or paste an emoji", text: $customText)
                    .focused($customFocused)
                    .submitLabel(.done)
                    .onSubmit(addCustom)
                    .onChange(of: customText) { _, _ in customError = nil }
                    .fieldChrome(focused: customFocused, invalid: customError != nil)
                Button("Add", action: addCustom)
                    .buttonStyle(.pill(.secondary))
                    .frame(width: 84)
                    .disabled(customText.isEmpty || !config.canAddAccessory)
            }
            if let customError { InlineMessage(text: customError) }
            Text("Tip: switch to the emoji keyboard (the 🌐 key).")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: Mutations

    private func add(_ emoji: String) {
        guard config.canAddAccessory else { return }
        let a = WearableCatalog.defaultAccessory(for: emoji, dino: dino, index: config.accessories.count)
        withAnimation(.snappy) {
            config.accessories.append(a)
            selectedID = a.id
        }
        Haptics.selection()
    }

    private func addCustom() {
        guard !customText.isEmpty else { return }
        guard let emoji = AvatarAccessory.firstEmoji(in: customText) else {
            customError = "That isn't an emoji. Try one from the emoji keyboard."
            return
        }
        add(emoji)
        customText = ""
        customFocused = false
    }

    private func edit(_ id: String, _ change: (inout AvatarAccessory) -> Void) {
        guard let i = config.accessories.firstIndex(where: { $0.id == id }) else { return }
        var a = config.accessories[i]
        change(&a)
        config.accessories[i] = a.clamped()
    }

    private func remove(_ id: String) {
        withAnimation(.snappy) {
            config.accessories.removeAll { $0.id == id }
            if selectedID == id { selectedID = nil }
        }
        Haptics.selection()
    }

    // MARK: Layout helper

    private func section<C: View>(_ title: String, trailing: String? = nil, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let trailing { Text(trailing).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            }
            content()
        }
    }
}

// MARK: - Canvas (live preview + gesture handles)

/// Renders the real `AvatarView` (so the preview is exactly what everyone sees) and lays a transparent,
/// gesture-handling proxy over each wearable.
struct AvatarCanvas: View {
    @Binding var config: AvatarConfig
    @Binding var selectedID: String?
    var name: String?
    var id: String?

    @Environment(\.dynamicTypeSize) private var typeSize
    private var side: CGFloat { typeSize.isAccessibilitySize ? 240 : 200 }

    var body: some View {
        ZStack {
            AvatarView(config: config, size: side, name: name, id: id)
                .accessibilityHidden(true)
            ZStack {
              ForEach(Array(config.accessories.enumerated()), id: \.element.id) { index, a in
                AccessoryHandle(
                    accessory: a, canvas: side, isSelected: a.id == selectedID,
                    label: "\(WearableCatalog.name(for: a.emoji)), wearable \(index + 1) of \(config.accessories.count)",
                    onSelect: { selectedID = a.id },
                    onEdit: { change in edit(a.id, change) },
                    onRemove: { remove(a.id) })
              }
            }
            .frame(width: side, height: side)
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
        .onTapGesture { selectedID = nil }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Avatar preview")
    }

    private func edit(_ id: String, _ change: (inout AvatarAccessory) -> Void) {
        guard let i = config.accessories.firstIndex(where: { $0.id == id }) else { return }
        var a = config.accessories[i]
        change(&a)
        config.accessories[i] = a.clamped()
    }

    private func remove(_ id: String) {
        config.accessories.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
    }
}

/// VoiceOver: one element per wearable with actions for everything the gestures do.
private struct AccessoryAccessibility: ViewModifier {
    let label: String
    let isSelected: Bool
    let onSelect: () -> Void
    let onEdit: ((inout AvatarAccessory) -> Void) -> Void
    let onRemove: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityHint("Double tap to select. Use the actions rotor to move, resize, rotate or remove.")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onSelect() }
            .accessibilityAction(named: "Move up") { onEdit { $0.y -= 0.05 } }
            .accessibilityAction(named: "Move down") { onEdit { $0.y += 0.05 } }
            .accessibilityAction(named: "Move left") { onEdit { $0.x -= 0.05 } }
            .accessibilityAction(named: "Move right") { onEdit { $0.x += 0.05 } }
            .accessibilityAction(named: "Larger") { onEdit { $0.scale *= 1.15 } }
            .accessibilityAction(named: "Smaller") { onEdit { $0.scale /= 1.15 } }
            .accessibilityAction(named: "Rotate left") { onEdit { $0.rotation -= 15 } }
            .accessibilityAction(named: "Rotate right") { onEdit { $0.rotation += 15 } }
            .accessibilityAction(named: "Remove") { onRemove() }
    }
}

/// Transparent touch target over one wearable. Drag moves, pinch resizes, twist rotates, tap selects.
private struct AccessoryHandle: View {
    let accessory: AvatarAccessory
    let canvas: CGFloat
    let isSelected: Bool
    let label: String
    let onSelect: () -> Void
    let onEdit: ((inout AvatarAccessory) -> Void) -> Void
    let onRemove: () -> Void

    @State private var dragBase: (x: Double, y: Double)?
    @State private var scaleBase: Double?
    @State private var rotationBase: Double?

    private var side: CGFloat { max(48, CGFloat(accessory.scale) * canvas * 1.25) }

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            .foregroundStyle(isSelected ? Color.white : Color.clear)
            .shadow(color: .black.opacity(isSelected ? 0.5 : 0), radius: 1)
            .frame(width: side, height: side)
            .rotationEffect(.degrees(accessory.rotation))
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelect)
            .gesture(drag)
            .simultaneousGesture(pinch)
            .simultaneousGesture(twist)
            .position(x: accessory.x * canvas, y: accessory.y * canvas)
            .modifier(AccessoryAccessibility(label: label, isSelected: isSelected,
                                             onSelect: onSelect, onEdit: onEdit, onRemove: onRemove))
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                if dragBase == nil { dragBase = (accessory.x, accessory.y); onSelect() }
                guard let base = dragBase else { return }
                onEdit {
                    $0.x = base.x + Double(v.translation.width / canvas)
                    $0.y = base.y + Double(v.translation.height / canvas)
                }
            }
            .onEnded { _ in dragBase = nil }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if scaleBase == nil { scaleBase = accessory.scale; onSelect() }
                guard let base = scaleBase else { return }
                onEdit { $0.scale = base * Double(v.magnification) }
            }
            .onEnded { _ in scaleBase = nil }
    }

    private var twist: some Gesture {
        RotateGesture()
            .onChanged { v in
                if rotationBase == nil { rotationBase = accessory.rotation; onSelect() }
                guard let base = rotationBase else { return }
                onEdit { $0.rotation = base + v.rotation.degrees }
            }
            .onEnded { _ in rotationBase = nil }
    }
}

#Preview("Editor") {
    struct Demo: View {
        @State var config = AvatarConfig.dressed("trex", "🎩", "🕶️")
        var body: some View {
            ScrollView { AvatarEditorView(config: $config, name: "Alex", id: "a").padding() }
        }
    }
    return Demo()
}
