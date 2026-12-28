// SPDX-License-Identifier: AGPL-3.0-only
func sampleCheck(_ runtime: DeviceCheck.Runtime, triangles: Int = 12, metal: String? = "Test GPU") -> DeviceCheck {
    DeviceCheck(runtime: runtime, version: "test build", source: "test ref",
                system: "test OS", metal: metal, triangles: triangles)
}

let steps = DeviceCheck.Step.allCases
let allPassed = Dictionary(uniqueKeysWithValues: steps.map { ($0, DeviceCheck.Result.passed) })
func outcome(current: Bool = true, bytes: Int64 = 1234, critical: Int = 0, blocker: String? = nil) -> DeviceCheck.Slice {
    DeviceCheck.Slice(jobID: 67890, current: current, bytes: bytes, printSeconds: 30.5,
                      warnings: 2, critical: critical, blocker: blocker)
}
var physical = sampleCheck(.iPad)
physical.slice = outcome()
physical.scene = .init(objects: 1, instances: 2, plates: 3)
physical.hardware = .init(memory: 4_294_967_296, processors: 6, active: 4, thermal: "Fair", lowPower: true)
let fresh = physical.report([:])
precondition(fresh.contains("test build") && fresh.contains("test ref"))
precondition(fresh.contains("Scene triangles · 12") && fresh.contains("Test GPU"))
for step in steps {
    precondition(fresh.contains(step.rawValue + " · Untested"))
    precondition(physical.report(allPassed).contains(step.rawValue + " · Pass"))
}
for runtime in [DeviceCheck.Runtime.simulator, .other] {
    let check = sampleCheck(runtime)
    precondition(!steps.contains(where: check.canPass))
    precondition(!check.report(allPassed).contains(" · Pass"))
    precondition(check.report(allPassed).contains("Physical iPad checks unavailable"))
}
for check in [sampleCheck(.iPad, triangles: 0), sampleCheck(.iPad, metal: nil)] {
    precondition(check.canPass(.install) && check.canPass(.launch))
    for step in [DeviceCheck.Step.model, .gestures, .pointer, .pencil] {
        precondition(!check.canPass(step))
        precondition(check.report(allPassed).contains(step.rawValue + " · Untested"))
        precondition(check.report([step: .failed]).contains(step.rawValue + " · Fail"))
    }
}
for line in ["4.00 GiB", "4 active of 6", "Thermal state · Fair", "Low Power Mode · On",
             "Objects · 1 / Instances · 2 / Plates · 3", "1234 bytes", "30.5 s", "2 total, 0 critical"] {
    precondition(fresh.contains(line))
}
precondition(!fresh.contains("67890"))
precondition(physical.progress([.install: .passed, .pencil: .failed]) == "1 passed · 1 failed · 8 untested")
for invalid in [nil, outcome(current: false), outcome(bytes: 0)] {
    var check = sampleCheck(.iPad)
    check.slice = invalid
    for step in [DeviceCheck.Step.slice, .layers, .export] {
        precondition(!check.canPass(step))
        precondition(check.observation(step, in: allPassed) == .pending)
        precondition(check.observation(step, in: [step: .failed]) == .failed)
    }
    precondition(!check.report(allPassed).contains("1234 bytes"))
}
for blocked in [outcome(critical: 1), outcome(blocker: "Single plate required")] {
    var check = sampleCheck(.iPad)
    check.slice = blocked
    precondition(check.canPass(.slice) && check.canPass(.layers))
    precondition(!check.canPass(.export))
    precondition(check.report(allPassed).contains(DeviceCheck.Step.export.rawValue + " · Untested"))
}
var temperatureCheck = sampleCheck(.iPad)
temperatureCheck.slice = outcome(critical: 1)
temperatureCheck.slice?.bedCritical = 1
precondition(temperatureCheck.canPass(.export))
precondition(temperatureCheck.summary.contains("1 critical") && temperatureCheck.summary.contains("1000C001"))
temperatureCheck.slice = outcome(critical: 2)
temperatureCheck.slice?.bedCritical = 1
precondition(!temperatureCheck.canPass(.export))
var noGPU = sampleCheck(.iPad, metal: nil)
noGPU.slice = outcome()
precondition(noGPU.canPass(.slice) && !noGPU.canPass(.layers))

var readbackCheck = sampleCheck(.iPad)
readbackCheck.slice = outcome()
precondition(readbackCheck.summary.contains("No verified copy"))
readbackCheck.slice?.verifiedCopy = true
precondition(readbackCheck.summary.contains("Saved file readback · Byte match"))
precondition(readbackCheck.report([:]).contains(DeviceCheck.Step.export.rawValue + " · Untested"))
readbackCheck.slice = outcome(current: false)
readbackCheck.slice?.verifiedCopy = true
precondition(!readbackCheck.summary.contains("Byte match"))
