// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import MetalKit
import simd
import OrcaBridge
import UIKit
import UIKit.UIGestureRecognizerSubclass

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
    var finish: ((PaintTarget, [EnginePlater.PaintDab]) -> Void)?
    var report: ((String) -> Void)?
    private var active: PaintTarget?
    private var dabs: [EnginePlater.PaintDab] = []
    private var previous: CGPoint?
    private var spacing: CGFloat = 4
    private var samples = 0
    private let trace = CAShapeLayer()
    private let path = UIBezierPath()

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, touch.type == .pencil, let brush else {
            state = .failed
            return
        }
        active = brush
        state = .began
        trace.fillColor = (brush.state == 0 ? UIColor.systemGray : UIColor.systemBlue)
            .withAlphaComponent(0.35).cgColor
        trace.actions = ["path": NSNull()]
        view?.layer.addSublayer(trace)
        sample(touch.location(in: view), touch: touch)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        advance(touch, event: event)
        if state == .began || state == .changed { state = .changed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { advance(touch, event: event) }
        guard state == .began || state == .changed else { return }
        if let active, active.matches(brush), !dabs.isEmpty {
            finish?(active, dabs)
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
        trace.removeFromSuperlayer()
        trace.path = nil
        path.removeAllPoints()
        previous = nil
        active = nil
        samples = 0
        spacing = 4
        dabs.removeAll()
    }

    private func advance(_ touch: UITouch, event: UIEvent) {
        PencilBrush.visitSamples(touch, coalesced: event.coalescedTouches(for: touch)) { sample in
            guard state == .began || state == .changed else { return false }
            advance(sample)
            return state == .began || state == .changed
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
        while state == .began || state == .changed, let start = previous,
              let next = PencilBrush.next(from: start, toward: end, spacing: spacing) {
            sample(next, touch: touch)
        }
    }

    private func sample(_ point: CGPoint, touch: UITouch) {
        guard let active, active.matches(brush), let renderer, let canvas = view as? MTKView else {
            state = .cancelled
            return
        }
        // Bound surface hit testing and the work submitted on lift.
        guard samples < 2 * PencilBrush.maxDabs, dabs.count < PencilBrush.maxDabs else {
            report?("Stroke too long. Use a larger brush or a shorter stroke.")
            state = .cancelled
            return
        }
        samples += 1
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
