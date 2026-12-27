// SPDX-License-Identifier: AGPL-3.0-only
// Swift interpreter checks with OrcaPad's CalibrationNumber and TransformEntry.
precondition(TransformEntry.value(" 1,25 ") == 1.25)
precondition(TransformEntry.value("−0,5") == -0.5)
precondition(TransformEntry.value("-0.5") == -0.5)
precondition(TransformEntry.value("0") == 0)
for invalid in ["", ".", "12,3.4", "2,5 mm", "NaN", "-inf", "1e999"] {
    precondition(TransformEntry.value(invalid) == nil)
}
let scaleLimits = 1.0...10_000.0
precondition(TransformEntry.value("0,99", within: scaleLimits) == nil)
precondition(TransformEntry.value("1", within: scaleLimits) == 1)
precondition(TransformEntry.value("10000", within: scaleLimits) == 10_000)
precondition(TransformEntry.value("10000,01", within: scaleLimits) == nil)
precondition(TransformEntry.degrees("-12,5") == -12.5)
precondition(TransformEntry.degrees("0") == nil)
precondition(TransformEntry.degrees("1e308") == nil)
precondition(TransformEntry.radians(90) == Double.pi / 2)
precondition(TransformEntry.radians(.nan) == nil)
precondition(TransformEntry.radians(.infinity) == nil)
precondition(TransformEntry.height("10,25", percent: false, maximum: 20) == 10.25)
precondition(TransformEntry.height("50", percent: true, maximum: 20) == 10)
precondition(TransformEntry.height("100", percent: true, maximum: 20) == 20)
precondition(TransformEntry.height("0", percent: true, maximum: 20) == 0)
precondition(TransformEntry.height("101", percent: true, maximum: 20) == nil)
precondition(TransformEntry.height("21", percent: false, maximum: 20) == nil)
precondition(TransformEntry.height("-1", percent: false, maximum: 20) == nil)
precondition(TransformEntry.height("1", percent: false, maximum: .nan) == nil)
