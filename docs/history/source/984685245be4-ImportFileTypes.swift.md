# ImportFileTypes.swift

[Project history](../README.md) · [Revision 984685245be4](../commits-2026-11.md#revision-984685245be4)

Original path `Locus/Support/ImportFileTypes.swift`<br>
Source SHA-256 `a3b20a22169a3dff2f69d327587d8ba67a8b3fad4d46978fe4150eff4fb923ba`<br>
Historical listing. Original license and attribution apply. See [credits](../../../NOTICE.md).

````swift
import UniformTypeIdentifiers

enum ImportFileTypes {
    static let gpx = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
    static let gpxImport = matching("gpx", fallbacks: [gpx, .xml, .text, .data, .item])
    static let backupImport = matching("json", fallbacks: [.json, .text, .data, .item])

    private static func matching(_ filenameExtension: String, fallbacks: [UTType]) -> [UTType] {
        // Providers can declare their own types for the same extension, or
        // report a generic type. The bounded content reader makes the final check.
        let specific = UTType.types(tag: filenameExtension, tagClass: .filenameExtension, conformingTo: nil)
        var seen = Set<String>()
        return (specific + fallbacks).filter { seen.insert($0.identifier).inserted }
    }
}
````
