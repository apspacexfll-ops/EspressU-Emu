// Copyright (c) 2026 EspressU (https://espressu.dev).
//
// Crema Licence: non-commercial use only. Anything that contains or is derived from this
// file must be fully open source, keep this file under the Crema Licence, keep this notice
// in every copy, and credit "Crema touch controls by EspressU (https://espressu.dev)" in
// its source, About screen, README, website, store page, release notes and ads.
// Full text: LICENSE.txt in the Crema folder. Not covered by MPL-2.0.

import Foundation

/// Phone-style touch modes layered on Crema: a left stick that appears under the thumb, a camera
/// you swipe, and a double tap that centres it.
struct CremaTouchOptions: Equatable {
    var floatingStick = CremaTouchModes.defaultFloatingStick
    var swipeCamera = CremaTouchModes.defaultSwipeCamera
    var swipeSpeed = CremaTouchModes.defaultSwipeSpeed
    var doubleTapCenter = CremaTouchModes.defaultDoubleTapCenter
}

enum CremaTouchModes {
    static let floatingStickKey = "windwaker.touch.floatingStick"
    static let swipeCameraKey = "windwaker.touch.swipeCamera"
    static let swipeSpeedKey = "windwaker.touch.swipeSpeed"
    static let doubleTapCenterKey = "windwaker.touch.doubleTapCenter"

    static let defaultFloatingStick = true
    static let defaultSwipeCamera = true
    static let defaultSwipeSpeed: Double = 1.0
    static let defaultDoubleTapCenter = true

    static let minSwipeSpeed: Double = 0.4
    static let maxSwipeSpeed: Double = 2.5

    /// Puts the four options back to how this edition ships them.
    static func reset() {
        let defaults = UserDefaults.standard
        for key in [floatingStickKey, swipeCameraKey, swipeSpeedKey, doubleTapCenterKey] {
            defaults.removeObject(forKey: key)
        }
    }
}
