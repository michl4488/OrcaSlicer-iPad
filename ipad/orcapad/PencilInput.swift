// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import SwiftUI
import MetalKit
import simd
import OrcaBridge
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Both menus use the same choice. A stroke freezes its guide at touch-down.
struct PencilGuidePicker: View {
    @AppStorage(PencilBrush.Guide.key) private var guide = PencilBrush.Guide.freehand
    var body: some View {
        Picker("Pencil stroke", selection: $guide) {
            ForEach(PencilBrush.Guide.allCases, id: \.self) { option in
                Text(option.rawValue).tag(option)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("paint.strokeGuide")
    }
}

/// The bridge stores paint on a volume, in the first instance's world frame.
/// Freeze the selection and brush for the full lifetime of a stroke.
struct PaintTarget: Sendable {
    let documentID: DocumentID
    let revision: DocumentRevision
    let selection: InstanceSelection
    let volume: VolumeID
    let layer: EnginePlater.PaintLayer
    let state: Int32
    let tool: PencilBrush.Tool
    let angle: Double
    let radius: Double
    let pressure: Bool
    let response: PencilBrush.Response
    let first: simd_double4x4
    let selected: simd_double4x4

    func matches(_ other: PaintTarget?) -> Bool {
        guard let other else { return false }
        return documentID == other.documentID && revision == other.revision &&
            selection == other.selection && volume == other.volume && layer == other.layer &&
            state == other.state && tool == other.tool && angle == other.angle &&
            radius == other.radius && pressure == other.pressure && response == other.response
    }

    @MainActor
    func sample(_ location: CGPoint, in view: MTKView, renderer: Renderer,
                radiusMM: Double) -> (EnginePlater.PaintDab, CGFloat)? {
        guard let face = renderer.pickFace(at: location, in: view),
              face.objectID == selection.objectID, face.instanceID == selection.instanceID,
              renderer.paintVolume(for: face) == volume else { return nil }
        let ray = CoordinateMapper.engineDelta(fromViewer: renderer.screenRay(at: location, in: view).dir)
        let direction = first * (selected.inverse * SIMD4<Double>(SIMD3<Double>(ray), 0))
        let hit = first * SIMD4<Double>(face.objectPoint, 1)
        let dab = EnginePlater.PaintDab(
            point: SIMD3(hit.x, hit.y, hit.z),
            direction: simd_normalize(SIMD3(direction.x, direction.y, direction.z)),
            radius: radiusMM)
        // A fill previews its seed, independent of pressure or brush size.
        if tool != .brush { return (dab, 6) }
        // The picker's enginePoint is relative to the bed center.
        let center = CoordinateMapper.viewerPoint(fromEngine: SIMD3<Float>(face.enginePoint), bedCenter: .zero)
        let edge = center + renderer.camera.right * Float(radiusMM)
        let screen = renderer.projectToScreen(edge, in: view) ?? location
        return (dab, hypot(screen.x - location.x, screen.y - location.y))
    }
}

/// Keep Pencil contacts separate from the finger orbit, pinch and pointer gestures.
/// Only a completed stroke reaches the document. The temporary trace is view-only.
@MainActor
final class PencilStrokeRecognizer: UIGestureRecognizer {
    weak var renderer: Renderer?
    var brush: PaintTarget?
    var finish: ((PaintTarget, [EnginePlater.PaintDab], Bool) -> Void)?
    var report: ((String) -> Void)?
    private var active: PaintTarget?
    private var dabs: [EnginePlater.PaintDab] = []
    private var guide = PencilBrush.Guide.freehand
    private var lineStart: CGPoint?
    private var lineRadius = 0.0
    private var previous: CGPoint?
    private var spacing: CGFloat = 4
    private var budget = PencilBrush.StrokeBudget()
    private let trace = CAShapeLayer()
    private let path = UIBezierPath()
    private let readout: UILabel = {
        let label = UILabel()
        label.isUserInteractionEnabled = false
        label.isAccessibilityElement = false
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        label.textAlignment = .center
        label.backgroundColor = UIColor.black.withAlphaComponent(0.82)
        label.layer.cornerRadius = 8
        label.clipsToBounds = true
        return label
    }()

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, touch.type == .pencil, let brush, let renderer else {
            state = .failed
            return
        }
        active = brush
        state = .began
        if brush.state == 0 {
            trace.fillColor = UIColor.systemGray.withAlphaComponent(0.45).cgColor
        } else {
            let tint = renderer.paintTint(UInt8(clamping: brush.state), layer: brush.layer)
            trace.fillColor = UIColor(red: CGFloat(tint.x), green: CGFloat(tint.y),
                                      blue: CGFloat(tint.z), alpha: 0.5).cgColor
        }
        trace.actions = ["path": NSNull()]
        view?.layer.addSublayer(trace)
        if brush.tool == .brush, let raw = UserDefaults.standard.string(forKey: PencilBrush.Guide.key),
           let selected = PencilBrush.Guide(rawValue: raw), selected != .freehand {
            guide = selected
            lineStart = touch.location(in: view)
            lineRadius = brush.radius
            trace.strokeColor = trace.fillColor
            trace.fillColor = nil
            trace.lineWidth = 3
            trace.lineDashPattern = [7, 3]
            previewLine(touch)
            return
        }
        sample(touch.location(in: view), touch: touch)
        updateReadout(at: touch.location(in: view))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        if lineStart != nil {
            previewLine(touch)
            if state == .began { state = .changed }
            return
        }
        advance(touch, event: event)
        if state == .began || state == .changed {
            state = .changed
            updateReadout(at: touch.location(in: view))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if lineStart != nil {
            guard let touch = touches.first, state == .began || state == .changed else {
                state = .cancelled
                return
            }
            finishLine(touch)
            return
        }
        if let touch = touches.first { advance(touch, event: event) }
        guard state == .began || state == .changed else { return }
        if let active, active.matches(brush), !dabs.isEmpty {
            finish?(active, dabs, budget.exceeded)
        } else {
            report?("Select a model part and draw on its surface.")
        }
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .cancelled
    }

    override func reset() {
        super.reset()
        readout.removeFromSuperview()
        trace.removeFromSuperlayer()
        trace.path = nil
        trace.strokeColor = nil
        trace.lineDashPattern = nil
        lineStart = nil
        guide = .freehand
        path.removeAllPoints()
        previous = nil
        active = nil
        budget = PencilBrush.StrokeBudget()
        spacing = 4
        dabs.removeAll()
    }

    private func previewLine(_ touch: UITouch) {
        guard let start = lineStart, let active, active.matches(brush), let view,
              let end = guide.endpoint(from: start, to: touch.location(in: view)) else {
            state = .cancelled
            return
        }
        if active.pressure && touch.phase != .ended && touch.force > 0 {
            lineRadius = PencilBrush.radius(active.radius, force: Double(touch.force),
                maximum: Double(touch.maximumPossibleForce), response: active.response)
        }
        let line = UIBezierPath()
        line.move(to: start)
        line.addLine(to: end)
        line.append(UIBezierPath(ovalIn: CGRect(x: end.x - 4, y: end.y - 4, width: 8, height: 8)))
        trace.path = line.cgPath
        let angle = atan2(start.y - end.y, end.x - start.x) * 180 / CGFloat.pi
        showReadout(String(format: "%.0f° · R %.2f mm", angle, lineRadius), at: end, in: view)
    }

    private func finishLine(_ touch: UITouch) {
        guard let active, active.matches(brush), let canvas = view as? MTKView, let renderer,
              let start = lineStart, let end = guide.endpoint(from: start, to: touch.location(in: canvas)) else {
            state = .cancelled
            return
        }
        let complete = PencilBrush.Guide.trace(from: start, to: end) { point in
            guard canvas.bounds.contains(point),
                  let (dab, radius) = active.sample(point, in: canvas, renderer: renderer,
                                                    radiusMM: lineRadius) else { return nil }
            dabs.append(dab)
            return PencilBrush.spacing(projectedRadius: radius)
        }
        guard complete else {
            report?(dabs.count == PencilBrush.maxDabs
                ? "Line too long. Use a larger brush or draw a shorter line."
                : "Line left the selected part. Keep both ends and the path on its surface.")
            dabs.removeAll()
            state = .cancelled
            return
        }
        finish?(active, dabs, false)
        state = .ended
    }

    private var remaining: Int {
        PencilBrush.remaining(dabs: dabs.count, probes: budget.probes)
    }

    // Refresh at most once per UIKit event, even with multiple coalesced samples.
    private func updateReadout(at point: CGPoint) {
        guard active?.tool == .brush, let radius = dabs.last?.radius, let view else { return }
        let text = budget.exceeded ? "Limit · Lift to review" :
            PencilBrush.readout(radius: radius, remaining: remaining)
        showReadout(text, at: point, in: view)
    }

    private func showReadout(_ text: String, at point: CGPoint, in view: UIView) {
        if readout.text != text {
            readout.text = text
            readout.textColor = remaining <= PencilBrush.warningThreshold ? .systemYellow : .white
        }
        let area = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: 4, dy: 4)
        let size = CGSize(width: ceil(readout.intrinsicContentSize.width) + 20, height: 30)
        guard let frame = PencilBrush.readoutFrame(at: point, size: size, in: area) else {
            readout.removeFromSuperview()
            return
        }
        readout.frame = frame
        if readout.superview == nil { view.addSubview(readout) }
    }

    private func advance(_ touch: UITouch, event: UIEvent) {
        guard !budget.exceeded else { return }
        PencilBrush.visitSamples(touch, coalesced: event.coalescedTouches(for: touch)) { sample in
            guard state == .began || state == .changed else { return false }
            advance(sample)
            return !budget.exceeded && (state == .began || state == .changed)
        }
    }

    private func advance(_ touch: UITouch) {
        let end = touch.location(in: view)
        // A fill must remain a tap. Retain the original hit and cancel on
        // motion even if the Pencil subsequently returns to its starting point.
        if let active, active.tool != .brush {
            guard let start = previous, PencilBrush.isTap(from: start, to: end) else {
                state = .cancelled
                return
            }
            return
        }
        while !budget.exceeded, state == .began || state == .changed, let start = previous,
              let next = PencilBrush.next(from: start, toward: end, spacing: spacing,
                                          finishing: touch.phase == .ended) {
            sample(next, touch: touch)
        }
    }

    private func sample(_ point: CGPoint, touch: UITouch) {
        guard let active, active.matches(brush), let renderer, let canvas = view as? MTKView else {
            state = .cancelled
            return
        }
        // Bound surface hit testing and the work submitted on lift.
        guard budget.beginSample(dabs: dabs.count) else { return }
        previous = point
        let radius = active.tool == .brush && active.pressure && touch.phase != .ended
            ? PencilBrush.radius(active.radius, force: Double(touch.force),
                                 maximum: Double(touch.maximumPossibleForce), response: active.response)
            : dabs.last?.radius ?? active.radius
        guard let (dab, size) = active.sample(point, in: canvas, renderer: renderer,
                                              radiusMM: radius) else {
            spacing = 4
            return
        }
        dabs.append(dab)
        spacing = PencilBrush.spacing(projectedRadius: size)
        let r = size.isFinite ? min(160, max(2, size)) : 2
        path.append(UIBezierPath(ovalIn: CGRect(x: point.x - r, y: point.y - r, width: 2*r, height: 2*r)))
        trace.path = path.cgPath
    }
}
