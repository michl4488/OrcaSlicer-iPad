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
        if let d = diameter, d.isFinite, d > 0, (d * d).isFinite, d * d > 0,
           (modelVolumeMM3 / (.pi * (d * d / 4))).isFinite {
            filamentDiameterMM = d
            filamentLengthMM = modelVolumeMM3 / (.pi * (d * d / 4))
            missingInputs = []
        } else {
            filamentDiameterMM = nil
            filamentLengthMM = nil
            missingInputs = ["filamentDiameterMM"]
        }
    }
}
