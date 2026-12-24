import SwiftUI
import SliceKit

private extension PathKind {
    var color: Color {
        switch self {
        case .contour: return .mint
        case .outerWall: return .orange
        case .innerWall: return .yellow
        case .gyroid: return .cyan
        case .bottomShell: return .pink
        case .topShell: return .green
        case .solidInfill: return .purple
        case .internalBridge: return .red
        }
    }
    var title: String {
        switch self {
        case .contour: return "Contour"
        case .outerWall: return "Outer wall"
        case .innerWall: return "Inner wall"
        case .gyroid: return "Gyroid"
        case .bottomShell: return "Bottom"
        case .topShell: return "Top"
        case .solidInfill: return "Solid"
        case .internalBridge: return "Internal bridge"
        }
    }
}

struct LayerPreview: View {
    let result: SlicedModel
    let name: String
    @State private var index = 0
    @State private var showTravel = false
    @State private var visible = Set(PathKind.allCases)

    var body: some View {
        VStack(spacing: 12) {
            Text(name).font(.headline).lineLimit(1)
            Text(result.preset.name).font(.subheadline)
            if let layer = result.layer(at: index) {
                let plan = showTravel ? layer.toolpath : nil
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135))], spacing: 8) {
                    ForEach(PathKind.allCases.filter { kind in
                        layer.paths.contains { $0.kind == kind }
                    }, id: \.self) { kind in
                        Button {
                            if !visible.insert(kind).inserted { visible.remove(kind) }
                        } label: {
                            Label(kind.title, systemImage: visible.contains(kind) ? "checkmark.circle.fill" : "circle")
                        }.tint(kind.color)
                    }
                    if result.preset.walls == 2 {
                        Button { showTravel.toggle() } label: {
                            Label("Travel", systemImage: showTravel ? "checkmark.circle.fill" : "circle")
                        }.tint(.white)
                    }
                }
                .padding(8)
                .background(Color(red: 0.04, green: 0.10, blue: 0.16), in: RoundedRectangle(cornerRadius: 16))
                Canvas { context, size in
                    let scale = 0.9 * min(size.width/result.size.x, size.height/result.size.y)
                    func project(_ p: CGPoint) -> CGPoint {
                        CGPoint(x: size.width/2 + (p.x-result.size.x/2)*scale,
                                y: size.height/2 - (p.y-result.size.y/2)*scale)
                    }
                    for kind in PathKind.allCases where visible.contains(kind) {
                        var path = Path()
                        for loop in layer.paths where loop.kind == kind {
                            for (i,p) in loop.points.enumerated() {
                                let point = project(p)
                                if i == 0 { path.move(to: point) }
                                else { path.addLine(to: point) }
                            }
                            if kind.isClosed { path.closeSubpath() }
                        }
                        if kind == .contour {
                            context.fill(path, with: .color(kind.color.opacity(0.13)), style: FillStyle(eoFill: true))
                        }
                        context.stroke(path, with: .color(kind.color), lineWidth: 1.5)
                    }
                    if let plan {
                        var travel = Path()
                        for move in plan.travels {
                            travel.move(to: project(move.start))
                            travel.addLine(to: project(move.end))
                        }
                        context.stroke(travel, with: .color(.white), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                .background(Color(red: 0.04, green: 0.10, blue: 0.16), in: RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel("Top view of layer \(index+1)")
                Text(String(format: "Section %.3f mm   ·   Print Z %.3f mm   ·   %.3f mm²",
                            layer.sliceZ, layer.printZ, layer.area)).monospacedDigit()
                Text(String(format: "Estimated walls · %.2f mm · %.3f mm³",
                            layer.wallLengthMM, layer.wallVolumeMM3)).monospacedDigit().font(.subheadline)
                if let estimate = result.materialEstimate(at: index), let total = result.estimatedModelMaterial {
                    Text(String(format: "Estimated material · Layer %.2f mm³ · Model %.2f mm³",
                                estimate.modelVolumeMM3, total.modelVolumeMM3))
                        .monospacedDigit().font(.footnote)
                        .accessibilityHint("Includes all generated paths, even hidden ones. Excludes travel and machine operations.")
                } else {
                    Text("Material estimate unavailable").font(.footnote)
                }
                if let plan {
                    Text(String(format: "Travel · %.2f mm · All paths on this layer", plan.travelMM))
                        .monospacedDigit().font(.footnote)
                }
                Stepper("Layer \(index+1) of \(result.count)", value: $index, in: 0...(result.count-1))
                Slider(value: Binding(get: { Double(index) }, set: { index = Int($0.rounded()) }),
                       in: 0...Double(max(result.count-1,1)), step: 1)
                    .disabled(result.count == 1).accessibilityLabel("Layer")
                Text(result.solidShells
                     ? "Solid shells · Gyroid \(result.gyroidPercent)% · Preview only, no G-code."
                     : "Wall preview only. No infill, supports or G-code.")
                    .foregroundStyle(.secondary).font(.footnote)
            }
        }.padding()
    }
}
