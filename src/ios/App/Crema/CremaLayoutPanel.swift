// Copyright (c) 2026 EspressU (https://espressu.dev).
//
// Crema Licence: non-commercial use only. Anything that contains or is derived from this
// file must be fully open source, keep this file under the Crema Licence, keep this notice
// in every copy, and credit "Crema touch controls by EspressU (https://espressu.dev)" in
// its source, About screen, README, website, store page, release notes and ads.
// Full text: LICENSE.txt in the Crema folder. Not covered by MPL-2.0.

import SwiftUI

/// The sheet shown while the player adjusts the on-screen controls. The controls behind it update live.
struct CremaLayoutPanel: View {
    let onEditElements: () -> Void
    let onDone: () -> Void

    @AppStorage(ControllerLayoutSettings.scaleKey) private var scale = ControllerLayoutSettings.defaultScale
    @AppStorage(ControllerLayoutSettings.opacityKey) private var opacity = ControllerLayoutSettings.defaultOpacity
    @AppStorage(ControllerLayoutSettings.stickSpacingKey) private var stickSpacing = ControllerLayoutSettings.defaultStickSpacing
    @AppStorage(ControllerLayoutSettings.shoulderOffsetKey) private var shoulderOffset = ControllerLayoutSettings.defaultShoulderOffset
    @AppStorage(ControllerLayoutSettings.hapticsKey) private var haptics = ControllerLayoutSettings.defaultHaptics
    @AppStorage(ControllerLayoutSettings.autoHideWithControllerKey) private var autoHide = ControllerLayoutSettings.defaultAutoHideWithController
    @AppStorage(ControllerLayoutSettings.deadzoneKey) private var deadzone = ControllerLayoutSettings.defaultDeadzone
    @AppStorage(CremaTouchModes.floatingStickKey) private var floatingStick = CremaTouchModes.defaultFloatingStick
    @AppStorage(CremaTouchModes.rightModeKey) private var rightMode = CremaTouchModes.defaultRightMode
    @AppStorage(CremaTouchModes.swipeSpeedKey) private var swipeSpeed = CremaTouchModes.defaultSwipeSpeed
    @AppStorage(CremaTouchModes.invertXKey) private var invertX = CremaTouchModes.defaultInvertX
    @AppStorage(CremaTouchModes.invertYKey) private var invertY = CremaTouchModes.defaultInvertY
    @AppStorage(CremaTouchModes.doubleTapCenterKey) private var doubleTapCenter = CremaTouchModes.defaultDoubleTapCenter
    @AppStorage(CremaTouchModes.tapConfirmKey) private var tapConfirm = CremaTouchModes.defaultTapConfirm
    @AppStorage(CremaTouchModes.combosKey) private var combos = CremaTouchModes.defaultCombos
    @AppStorage(CremaTouchModes.contextKey) private var context = CremaTouchModes.defaultContext
    /// Only one group is open at a time, so the panel stays short.
    @State private var openSection: String?

    var body: some View {
        LayoutPanelCard(rows: { rows }, footer: {
            LayoutPanelFooter(
                resetMessage: loc("Size, opacity, spacing, shoulder height, single moved or resized controls, haptics, controller hiding and deadzone go back to how EspressU ships, in every game."),
                onReset: reset,
                onDone: onDone)
        })
    }

    private func header(_ id: String, _ title: String, _ icon: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { openSection = (openSection == id) ? nil : id }
        } label: {
            HStack {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer(minLength: 8)
                Image(systemName: openSection == id ? "chevron.down" : "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.white.opacity(0.6))
            }
            .panelRowStyle()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func picker<T: Hashable>(_ title: String, selection: Binding<String>, options: [(T, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
            Picker(title, selection: selection) {
                ForEach(options.indices, id: \.self) { Text(options[$0].1).tag(options[$0].2) }
            }
            .pickerStyle(.segmented)
        }
        .panelRowStyle()
    }

    @ViewBuilder private var rows: some View {
        Button(action: onEditElements) {
            HStack {
                Label("Edit individual controls", systemImage: "hand.draw")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.white.opacity(0.6))
            }
            .panelRowStyle()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        header("layout", loc("Size and position"), "arrow.up.left.and.arrow.down.right")
        if openSection == "layout" {
            PanelSliderRow(loc("Control size"), leadingIcon: "minus.magnifyingglass", trailingIcon: "plus.magnifyingglass",
                           value: $scale,
                           range: ControllerLayoutSettings.minScale...ControllerLayoutSettings.maxScale)

            PanelSliderRow("Opacity", leadingIcon: "circle.lefthalf.filled", trailingIcon: "circle.fill",
                           value: $opacity, range: 0.2...1.0)

            PanelSliderRow(loc("Spacing between the two sides"),
                           leadingIcon: "arrow.right.and.line.vertical.and.arrow.left",
                           trailingIcon: "arrow.left.and.line.vertical.and.arrow.right",
                           value: $stickSpacing,
                           range: ControllerLayoutSettings.minStickSpacing...ControllerLayoutSettings.maxStickSpacing,
                           step: ControllerLayoutSettings.stickSpacingStep,
                           spokenValue: ControllerLayoutSettings.stickSpacingLabel(stickSpacing))

            if ControllerLayoutSettings.supportsShoulderOffset {
                PanelSliderRow(loc("Shoulder button height"), title: loc("L/R"), leadingIcon: "arrow.up.and.down",
                               value: $shoulderOffset,
                               range: ControllerLayoutSettings.minShoulderOffset...ControllerLayoutSettings.maxShoulderOffset,
                               step: ControllerLayoutSettings.shoulderOffsetStep,
                               spokenValue: ControllerLayoutSettings.shoulderOffsetLabel(shoulderOffset))
            }
        }

        header("movement", loc("Movement"), "figure.walk")
        if openSection == "movement" {
            PanelToggle(title: loc("Floating left stick"), isOn: $floatingStick)
            PanelSliderRow(loc("Stick deadzone"), title: loc("Deadzone"),
                           value: $deadzone,
                           range: ControllerLayoutSettings.minDeadzone...ControllerLayoutSettings.maxDeadzone,
                           spokenValue: deadzone <= 0.0005 ? "off" : "\(Int((deadzone * 100).rounded())) percent",
                           readout: deadzone <= 0.0005 ? "off" : "\(Int((deadzone * 100).rounded()))%")
        }

        header("camera", loc("Camera"), "camera.viewfinder")
        if openSection == "camera" {
            PanelCaption(text: loc("Swipe turns the camera as you drag. Swipe and hold keeps turning while your finger stays away from where it landed, with nothing drawn on screen. Floating stick draws a stick under your thumb."), prominent: false)
            picker(loc("Right side"), selection: $rightMode,
                   options: CremaRightMode.allCases.map { ($0, $0.title, $0.rawValue) })
            if rightMode == CremaRightMode.swipe.rawValue || rightMode == CremaRightMode.hold.rawValue {
                PanelSliderRow(loc("Camera swipe speed"), title: loc("Speed"), leadingIcon: "tortoise", trailingIcon: "hare",
                               value: $swipeSpeed,
                               range: CremaTouchModes.minSwipeSpeed...CremaTouchModes.maxSwipeSpeed,
                               spokenValue: String(format: "%.1f times", swipeSpeed),
                               readout: String(format: "%.1fx", swipeSpeed))
            }
            if rightMode != CremaRightMode.fixed.rawValue {
                PanelToggle(title: loc("Reverse left and right"), isOn: $invertX)
                PanelToggle(title: loc("Reverse up and down"), isOn: $invertY)
                PanelToggle(title: loc("Double tap to centre the camera"), isOn: $doubleTapCenter)
            }
        }

        header("buttons", loc("Buttons and taps"), "hand.tap")
        if openSection == "buttons" {
            PanelToggle(title: loc("One-touch combat moves"), isOn: $combos)
            PanelToggle(title: loc("Show what is equipped on the buttons"), isOn: $context)
            picker(loc("Tap the screen to press A"), selection: $tapConfirm,
                   options: CremaTapConfirm.allCases.map { ($0, $0.title, $0.rawValue) })
            PanelCaption(text: loc("For dialogs and \"press any button\" screens. Middle strip leaves the sides free for moving and aiming. Anywhere turns off double tap to centre."), prominent: false)
        }

        header("feedback", loc("Feedback and hiding"), "iphone.radiowaves.left.and.right")
        if openSection == "feedback" {
            if UIDevice.current.userInterfaceIdiom == .phone {
                PanelToggle(title: loc("Haptic feedback"), isOn: $haptics)
            }
            PanelToggle(title: loc("Hide on-screen controls when a controller is connected"), isOn: $autoHide)
        }
    }

    private func reset() {
        ControllerLayoutSettings.reset()
        haptics = ControllerLayoutSettings.defaultHaptics
        autoHide = ControllerLayoutSettings.defaultAutoHideWithController
        deadzone = ControllerLayoutSettings.defaultDeadzone
        CremaTouchModes.reset()
        floatingStick = CremaTouchModes.defaultFloatingStick
        rightMode = CremaTouchModes.defaultRightMode
        swipeSpeed = CremaTouchModes.defaultSwipeSpeed
        invertX = CremaTouchModes.defaultInvertX
        invertY = CremaTouchModes.defaultInvertY
        doubleTapCenter = CremaTouchModes.defaultDoubleTapCenter
        tapConfirm = CremaTouchModes.defaultTapConfirm
        combos = CremaTouchModes.defaultCombos
        context = CremaTouchModes.defaultContext
    }
}
