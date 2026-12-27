// SPDX-License-Identifier: AGPL-3.0-only
func sampleCheck(_ runtime: DeviceCheck.Runtime, triangles: Int = 12, metal: String? = "Test GPU") -> DeviceCheck {
    DeviceCheck(runtime: runtime, version: "test build", source: "test ref",
                system: "test OS", metal: metal, triangles: triangles)
}

let steps = DeviceCheck.Step.allCases
let allPassed = Dictionary(uniqueKeysWithValues: steps.map { ($0, DeviceCheck.Result.passed) })
let physical = sampleCheck(.iPad)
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
    for step in [DeviceCheck.Step.model, .gestures] {
        precondition(!check.canPass(step))
        precondition(check.report(allPassed).contains(step.rawValue + " · Untested"))
        precondition(check.report([step: .failed]).contains(step.rawValue + " · Fail"))
    }
}
