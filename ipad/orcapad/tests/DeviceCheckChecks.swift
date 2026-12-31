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
var totals = PreviewTotals()
precondition(totals.filamentM == nil && totals.weightG == nil && totals.cost == nil)
totals.addTravel(from: .zero, to: .init(3000, 4000, 0))
totals.addTravel(from: .zero, to: .init(0, 0, 1500))
totals.addTravel(from: .zero, to: .zero)
precondition(totals.travelMM == 6500 && totals.travelMoves == 2)
totals.addTool(volume: 1000, length: 0.4, weight: 1.24, pricePerKG: 20)
totals.addTool(volume: 0, length: 0, weight: 0, pricePerKG: 0)
totals.addTool(volume: 380, length: 0.17, weight: 0.47, pricePerKG: 20)
precondition(totals.materialText == "0.57 m · 1.71 g" && totals.travelText == "6.50 m")
precondition(abs((totals.cost ?? 0) - 0.0342) < 0.000001)
var partial = totals
partial.addTool(volume: 120, length: 0.05, weight: 0, pricePerKG: 20)
precondition(partial.weightG == nil && partial.filamentM != nil && partial.cost == nil)
partial.addTool(volume: 1, length: .infinity, weight: 2, pricePerKG: 20)
precondition(partial.filamentM == nil && partial.weightG == nil && partial.cost == nil)
partial.addTravel(from: .zero, to: .init(.nan, 0, 0))
partial.addTravel(from: .zero, to: .init(0, 1, 0))
precondition(partial.travelMM == nil && partial.travelText == "Unavailable")
var evidence = DeviceCheck.Evidence()
evidence.loaded(job: 67890, layer: 99, count: 100, totals: totals)
for step in [DeviceCheck.Step.travel, .material] {
    evidence.viewed(job: 67890, identity: "external:example", step: step)
    evidence.viewed(job: 67891, identity: "slice:67891", step: step)
    physical.slice?.evidence = evidence
    precondition(!physical.canPass(step))
    evidence.viewed(job: 67890, identity: "slice:67890", step: step)
}
var invalid = evidence
invalid.loaded(job: 67890, layer: 0, count: 100, totals: partial)
invalid.viewed(job: 67890, identity: "slice:67890", step: .travel)
invalid.viewed(job: 67890, identity: "slice:67890", step: .material)
precondition(!invalid.travelShown && !invalid.summaryShown)
invalid.loaded(job: 67891, layer: 0, count: 100, totals: totals)
invalid.viewed(job: 67890, identity: "slice:67890", step: .material)
precondition(!invalid.travelShown && !invalid.summaryShown)
for (name, destination) in [("external:test", 50), ("slice:67891", 50), ("slice:67890", 100), ("slice:67890", 99)] {
    evidence.navigate(job: 67890, identity: name, from: 99, to: destination, count: 100)
    precondition(!evidence.navigated)
}
evidence.navigate(job: 67890, identity: "slice:67890", from: 99, to: 42, count: 100)
precondition(evidence.navigated && !evidence.forJob(67891).navigated)
evidence.readback(job: 67890, packaged: true, matches: true)
evidence.readback(job: 67890, packaged: false, matches: true)
physical.slice?.evidence = evidence
physical.scene = .init(objects: 1, instances: 2, plates: 3)
physical.hardware = .init(memory: 4_294_967_296, processors: 6, active: 4, thermal: "Fair", lowPower: true)
let fresh = physical.report([:])
precondition(fresh.contains("Travel · 6.50 m") && fresh.contains("Filament · 0.57 m · 1.71 g"))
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
precondition(physical.progress([.install: .passed, .pencil: .failed]) == "1 passed · 1 failed · 11 untested")
for invalid in [nil, outcome(current: false), outcome(bytes: 0)] {
    var check = sampleCheck(.iPad)
    check.slice = invalid
    for step in [DeviceCheck.Step.slice, .layers, .travel, .material, .export, .archive] {
        precondition(!check.canPass(step))
        precondition(check.observation(step, in: allPassed) == .pending)
        precondition(check.observation(step, in: [step: .failed]) == .failed)
    }
    precondition(!check.report(allPassed).contains("1234 bytes"))
}
for blocked in [outcome(critical: 1), outcome(blocker: "Single plate required")] {
    var check = sampleCheck(.iPad)
    check.slice = blocked
    check.slice?.evidence = evidence
    precondition(check.canPass(.slice) && check.canPass(.layers))
    precondition(!check.canPass(.export) && !check.canPass(.archive))
    precondition(check.report(allPassed).contains(DeviceCheck.Step.export.rawValue + " · Untested"))
}
var temperatureCheck = sampleCheck(.iPad)
temperatureCheck.slice = outcome(critical: 1)
temperatureCheck.slice?.bedCritical = 1
temperatureCheck.slice?.evidence = evidence
precondition(temperatureCheck.canPass(.export) && temperatureCheck.canPass(.archive))
precondition(temperatureCheck.summary.contains("1 critical") && temperatureCheck.summary.contains("1000C001"))
temperatureCheck.slice = outcome(critical: 2)
temperatureCheck.slice?.evidence = evidence
temperatureCheck.slice?.bedCritical = 1
precondition(!temperatureCheck.canPass(.export))
var pyramid = sampleCheck(.iPad)
pyramid.slice = outcome(critical: 3)
pyramid.slice?.bedCritical = 1
pyramid.slice?.pairedTimelapse = true
precondition(!pyramid.canPass(.export) && !pyramid.canPass(.archive))
pyramid.slice?.evidence = evidence
precondition(pyramid.canPass(.export) && pyramid.canPass(.archive))
precondition(pyramid.summary.contains("1000C001 and timelapse"))
pyramid.slice?.pairedTimelapse = false
precondition(!pyramid.canPass(.export) && !pyramid.canPass(.archive))
var noGPU = sampleCheck(.iPad, metal: nil)
noGPU.slice = outcome()
noGPU.slice?.evidence = evidence
precondition(noGPU.canPass(.slice) && !noGPU.canPass(.layers))

var readbackCheck = sampleCheck(.iPad)
readbackCheck.slice = outcome()
precondition(readbackCheck.summary.contains("No verified copy"))
precondition(!readbackCheck.canPass(.layers) && !readbackCheck.canPass(.export) && !readbackCheck.canPass(.archive))
readbackCheck.slice?.evidence.readback(job: 67890, packaged: true, matches: true)
precondition(readbackCheck.summary.contains(".gcode.3mf · Byte match"))
precondition(readbackCheck.canPass(.archive) && !readbackCheck.canPass(.export))
precondition(readbackCheck.report([:]).contains(DeviceCheck.Step.archive.rawValue + " · Untested"))
readbackCheck.slice?.evidence.readback(job: 67890, packaged: false, matches: true)
precondition(readbackCheck.canPass(.archive) && readbackCheck.canPass(.export))
readbackCheck.slice?.evidence.readback(job: 67890, packaged: true, matches: false)
precondition(!readbackCheck.canPass(.archive) && readbackCheck.canPass(.export))
readbackCheck.slice?.evidence.readback(job: 67891, packaged: true, matches: true)
readbackCheck.slice?.evidence.readback(job: 67890, packaged: false, matches: true)
precondition(!readbackCheck.canPass(.archive) && !readbackCheck.canPass(.export))
readbackCheck.slice = outcome(current: false)
readbackCheck.slice?.evidence = evidence
precondition(!readbackCheck.summary.contains("Byte match"))
precondition(!readbackCheck.summary.contains("6.50 m") && !readbackCheck.summary.contains("1.71 g"))
