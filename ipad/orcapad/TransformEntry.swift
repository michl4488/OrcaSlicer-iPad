// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca integration, 2026-12-27. See ../AUTHORS.md.
import Foundation

enum TransformEntry {
    /// Reuse OrcaPad's finite dot/comma parser, accepting a pasted minus sign.
    static func value(_ text: String, within limits: ClosedRange<Double>? = nil) -> Double? {
        guard let number = CalibrationNumber.parse(text.replacingOccurrences(of: "−", with: "-")),
              limits?.contains(number) != false else { return nil }
        return number
    }

    static func height(_ text: String, percent: Bool, maximum: Double) -> Double? {
        guard maximum.isFinite, maximum > 0,
              let position = value(text, within: 0...(percent ? 100 : maximum)) else { return nil }
        return percent ? maximum * (position / 100) : position
    }

    static func degrees(_ text: String) -> Double? {
        guard let angle = value(text), radians(angle) != nil else { return nil }
        return angle
    }

    /// A finite degree input can still overflow during conversion.
    static func radians(_ degrees: Double) -> Double? {
        let angle = degrees * .pi / 180
        return angle.isFinite && angle != 0 ? angle : nil
    }
}
