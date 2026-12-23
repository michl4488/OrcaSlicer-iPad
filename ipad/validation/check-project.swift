// Validate the current flat App group and local package without an Apple SDK.
// Run from the ipad directory, before the much slower release build.
import Foundation

typealias Object = [String: Any]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Xcode project error: \(message)\n".utf8))
    exit(1)
}

let data = try Data(contentsOf: URL(fileURLWithPath: "iPadOrca.xcodeproj/project.pbxproj"))
guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? Object,
      let objects = plist["objects"] as? [String: Object] else {
    fail("Missing project objects")
}

func object(_ key: Any?, _ type: String) -> Object {
    guard let id = key as? String, let value = objects[id], value["isa"] as? String == type else {
        fail("Invalid \(type) reference: \(String(describing: key))")
    }
    return value
}

func ids(_ value: Object, _ field: String) -> [String] {
    guard let result = value[field] as? [String] else { fail("Missing \(field)") }
    return result
}

let project = object(plist["rootObject"], "PBXProject")
guard let target = ids(project, "targets").map({ object($0, "PBXNativeTarget") })
    .first(where: { $0["name"] as? String == "iPadOrca" }) else {
    fail("Missing iPadOrca target")
}

func files(in phase: String) -> [Object] {
    guard let key = ids(target, "buildPhases").first(where: { objects[$0]?["isa"] as? String == phase })
    else { fail("Missing \(phase)") }
    return ids(object(key, phase), "files").map { object($0, "PBXBuildFile") }
}

let app = "iPadOrca.swiftpm/App"
let root = object(project["mainGroup"], "PBXGroup")
guard let group = ids(root, "children").first(where: { objects[$0]?["path"] as? String == app })
else { fail("Missing \(app) group") }
let children = ids(object(group, "PBXGroup"), "children")
let sources = files(in: "PBXSourcesBuildPhase").map { file -> String in
    guard let ref = file["fileRef"] as? String, children.contains(ref),
          let name = object(ref, "PBXFileReference")["path"] as? String
    else { fail("Source outside the App group or missing file reference") }
    return name
}
let disk = try FileManager.default.contentsOfDirectory(atPath: app).filter { $0.hasSuffix(".swift") }
guard !disk.isEmpty, sources.sorted() == disk.sorted() else {
    fail("Compile Sources \(sources.sorted()) differs from App files \(disk.sorted())")
}

let linked = files(in: "PBXFrameworksBuildPhase").compactMap { $0["productRef"] as? String }
let packages = ids(project, "packageReferences")
guard ids(target, "packageProductDependencies").contains(where: { id in
    let product = object(id, "XCSwiftPackageProductDependency")
    guard linked.contains(id), product["productName"] as? String == "SliceKit",
          let ref = product["package"] as? String, packages.contains(ref) else { return false }
    return object(ref, "XCLocalSwiftPackageReference")["relativePath"] as? String == "iPadOrca.swiftpm/Core"
}) else { fail("The app must link SliceKit from iPadOrca.swiftpm/Core") }

print("Verified \(sources.count) Xcode app sources and local SliceKit linkage.")
