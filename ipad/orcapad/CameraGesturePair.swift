// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca integration, 2026-12-26. See ../AUTHORS.md.
import UIKit

/// Allow a combined zoom and pan without making object edits simultaneous.
@MainActor
final class CameraGesturePair: NSObject, UIGestureRecognizerDelegate {
    private weak var pan: UIPanGestureRecognizer?
    private weak var pinch: UIPinchGestureRecognizer?

    func connect(_ pan: UIPanGestureRecognizer, _ pinch: UIPinchGestureRecognizer) {
        self.pan = pan
        self.pinch = pinch
        pan.allowedScrollTypesMask = .all
        let cameraTouches = [UITouch.TouchType.direct, .indirect, .indirectPointer]
            .map { NSNumber(value: $0.rawValue) }
        pan.allowedTouchTypes = cameraTouches
        pinch.allowedTouchTypes = cameraTouches
        pan.delegate = self
        pinch.delegate = self
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        (gestureRecognizer === pan && other === pinch) ||
            (gestureRecognizer === pinch && other === pan)
    }
}
