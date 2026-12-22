import SwiftUI
import SceneKit
import simd
import SliceKit

// Recreate the scene only on a new model ID. Orbiting never rotates the STL.
struct ModelView: UIViewRepresentable {
    let mesh: SliceKit.Mesh

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .secondarySystemBackground
        view.scene = SCNScene()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        let center = (mesh.high + mesh.low) / 2
        let span = max(mesh.size.x, mesh.size.y, mesh.size.z)
        // Convert STL Z-up to SceneKit Y-up; normalized display units only.
        let vertices: [SCNVector3] = mesh.points.map {
            let v = ($0-center) / span
            return SCNVector3(Float(v.x), Float(v.z), -Float(v.y))
        }
        // STL may carry missing or stale facet normals. Derive flat normals
        // from the same vertex order as the C++ slice input.
        var normals: [SCNVector3] = []
        normals.reserveCapacity(vertices.count)
        for i in stride(from: 0, to: vertices.count, by: 3) {
            let a = mesh.points[i]
            let n = simd_cross(mesh.points[i+1] - a, mesh.points[i+2] - a)
            let unit = simd_length_squared(n) > 0 ? simd_normalize(n) : Vertex(0, 0, 1)
            let v = SCNVector3(Float(unit.x), Float(unit.z), -Float(unit.y))
            normals.append(v)
            normals.append(v)
            normals.append(v)
        }
        let indices = Array(UInt32(0)..<UInt32(vertices.count))
        let faces = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let model = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)], elements: [faces])
        let material = SCNMaterial()
        material.diffuse.contents = UIColor(red: 0.05, green: 0.72, blue: 0.62, alpha: 1)
        material.isDoubleSided = true
        material.lightingModel = .lambert
        model.materials = [material]
        let node = SCNNode(geometry: model)
        view.scene?.rootNode.addChildNode(node)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.001
        camera.position = SCNVector3(1.35, 1.12, 1.85)
        camera.look(at: SCNVector3Zero)
        view.scene?.rootNode.addChildNode(camera)
        view.pointOfView = camera
        view.defaultCameraController.target = SCNVector3Zero
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}
