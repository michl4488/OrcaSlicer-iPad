// AGPL v3. Nominal model geometry only. No purge, flow calibration or machine moves.
import Foundation

public struct MaterialEstimate: Encodable, Sendable {
    public let volumeByRoleMM3: [String: Double]
    public let modelVolumeMM3: Double
    public let filamentDiameterMM: Double?
    public let filamentLengthMM: Double?
    public let missingInputs: [String]

    init(volumes: [String: Double], diameter: Double?) {
        volumeByRoleMM3 = volumes
        modelVolumeMM3 = volumes.sorted { $0.key < $1.key }.reduce(0) { $0 + $1.value }
        if let d = diameter, let length = Self.filamentLength(volume: modelVolumeMM3, diameter: d) {
            filamentDiameterMM = d
            filamentLengthMM = length
            missingInputs = []
        } else {
            filamentDiameterMM = nil
            filamentLengthMM = nil
            missingInputs = ["filamentDiameterMM"]
        }
    }

    private static func filamentLength(volume: Double, diameter: Double) -> Double? {
        let area = Double.pi * diameter * diameter / 4
        guard diameter > 0, area.isFinite, area > 0 else { return nil }
        let length = volume / area
        return length.isFinite ? length : nil
    }

    /// Combine one single-material model without counting aggregate wall values twice.
    /// Always preserve volume, even if a common filament diameter is unavailable.
    public static func combined(_ layers: [Self]) -> Self? {
        guard let first = layers.first else { return nil }
        var totals: [String: Double] = [:]
        var diameter = first.filamentDiameterMM
        for layer in layers {
            if layer.filamentDiameterMM != diameter { diameter = nil }
            for (role, volume) in layer.volumeByRoleMM3 {
                totals[role, default: 0] += volume
            }
        }
        return Self(volumes: totals, diameter: diameter)
    }
}
