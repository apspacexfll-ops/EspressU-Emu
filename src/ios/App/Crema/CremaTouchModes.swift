// Copyright (c) 2026 EspressU (https://espressu.dev).
//
// Crema Licence: non-commercial use only. Anything that contains or is derived from this
// file must be fully open source, keep this file under the Crema Licence, keep this notice
// in every copy, and credit "Crema touch controls by EspressU (https://espressu.dev)" in
// its source, About screen, README, website, store page, release notes and ads.
// Full text: LICENSE.txt in the Crema folder. Not covered by MPL-2.0.

import Foundation

/// What the right side of the screen does with your thumb.
enum CremaRightMode: String, CaseIterable {
    case swipe, hold, floating, fixed

    var title: String {
        switch self {
        case .swipe: return loc("Swipe")
        case .hold: return loc("Swipe and hold")
        case .floating: return loc("Floating stick")
        case .fixed: return loc("Fixed stick")
        }
    }
}

/// What a quick tap on the screen does.
enum CremaTapConfirm: String, CaseIterable {
    case off, center, anywhere

    var title: String {
        switch self {
        case .off: return loc("Off")
        case .center: return loc("Middle strip")
        case .anywhere: return loc("Anywhere")
        }
    }
}

/// The one-touch moves. Each runs the GamePad button sequence for you.
enum CremaCombo: CaseIterable {
    case jumpAttack, verticalSlash, spinAttack, backflip

    var glyph: String {
        switch self {
        case .jumpAttack: return "JMP"
        case .verticalSlash: return "VRT"
        case .spinAttack: return "SPN"
        case .backflip: return "FLIP"
        }
    }

    struct Step {
        var keys: Set<CremaKey>
        var stick: CGPoint = .zero
        var milliseconds: Int
    }

    /// ZL is the target button on the GamePad. The stick points are y-up, so (0, -1) is back.
    var steps: [Step] {
        switch self {
        case .jumpAttack:
            return [Step(keys: [.zl], milliseconds: 90), Step(keys: [.zl, .a], milliseconds: 130), Step(keys: [.zl], milliseconds: 180)]
        case .verticalSlash:
            return [Step(keys: [.zl], milliseconds: 90), Step(keys: [.zl, .b], milliseconds: 130), Step(keys: [.zl], milliseconds: 180)]
        case .spinAttack:
            return [Step(keys: [.b], milliseconds: 1000)]
        case .backflip:
            return [Step(keys: [.zl], milliseconds: 90),
                    Step(keys: [.zl], stick: CGPoint(x: 0, y: -1), milliseconds: 90),
                    Step(keys: [.zl, .a], stick: CGPoint(x: 0, y: -1), milliseconds: 140),
                    Step(keys: [.zl], stick: CGPoint(x: 0, y: -1), milliseconds: 100)]
        }
    }
}

/// Phone-style touch modes layered on Crema.
struct CremaTouchOptions: Equatable {
    var floatingStick = CremaTouchModes.defaultFloatingStick
    var rightMode = CremaTouchModes.defaultRightMode
    var swipeSpeed = CremaTouchModes.defaultSwipeSpeed
    var invertX = CremaTouchModes.defaultInvertX
    var invertY = CremaTouchModes.defaultInvertY
    var doubleTapCenter = CremaTouchModes.defaultDoubleTapCenter
    var tapConfirm = CremaTouchModes.defaultTapConfirm
    var combos = CremaTouchModes.defaultCombos
    var context = CremaTouchModes.defaultContext
}

enum CremaTouchModes {
    static let floatingStickKey = "windwaker.touch.floatingStick"
    static let rightModeKey = "windwaker.touch.rightMode"
    static let swipeSpeedKey = "windwaker.touch.swipeSpeed"
    static let invertXKey = "windwaker.touch.invertX"
    static let invertYKey = "windwaker.touch.invertY"
    static let doubleTapCenterKey = "windwaker.touch.doubleTapCenter"
    static let tapConfirmKey = "windwaker.touch.tapConfirm"
    static let combosKey = "windwaker.touch.combos"
    static let contextKey = "windwaker.touch.context"

    static let defaultFloatingStick = true
    static let defaultRightMode = CremaRightMode.swipe.rawValue
    static let defaultSwipeSpeed: Double = 1.0
    static let defaultInvertX = false
    static let defaultInvertY = false
    static let defaultDoubleTapCenter = true
    static let defaultTapConfirm = CremaTapConfirm.center.rawValue
    static let defaultCombos = true
    static let defaultContext = true

    static let minSwipeSpeed: Double = 0.4
    static let maxSwipeSpeed: Double = 2.5

    static func options(floatingStick: Bool, rightMode: String, swipeSpeed: Double, invertX: Bool, invertY: Bool,
                        doubleTapCenter: Bool, tapConfirm: String, combos: Bool, context: Bool) -> CremaTouchOptions {
        CremaTouchOptions(floatingStick: floatingStick,
                          rightMode: CremaRightMode(rawValue: rightMode) ?? .swipe,
                          swipeSpeed: swipeSpeed, invertX: invertX, invertY: invertY,
                          doubleTapCenter: doubleTapCenter,
                          tapConfirm: CremaTapConfirm(rawValue: tapConfirm) ?? .center,
                          combos: combos, context: context)
    }

    /// Puts every option back to how this edition ships them.
    static func reset() {
        let defaults = UserDefaults.standard
        for key in [floatingStickKey, rightModeKey, swipeSpeedKey, invertXKey, invertYKey,
                    doubleTapCenterKey, tapConfirmKey, combosKey, contextKey] {
            defaults.removeObject(forKey: key)
        }
    }
}
