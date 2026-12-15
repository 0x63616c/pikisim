import Foundation
import PikiProtocol

// MARK: - UTType

public struct UTType: Hashable, Codable, Sendable {
    public let identifier: String

    public init?(_ identifier: String) {
        guard !identifier.isEmpty else { return nil }
        self.identifier = identifier
    }

    internal init(unchecked identifier: String) {
        self.identifier = identifier
    }

    public init?(filenameExtension: String, conformingTo supertype: UTType = .data) {
        let ext = filenameExtension.lowercased()
        guard !ext.isEmpty else { return nil }
        if let matched = Self.byExtension[ext], matched.conforms(to: supertype) {
            self = matched
        } else {
            self = UTType(unchecked: "dyn.ext.\(ext)")
        }
    }

    public init?(mimeType: String, conformingTo supertype: UTType = .data) {
        let mime = mimeType.lowercased()
        guard !mime.isEmpty else { return nil }
        if let matched = Self.byMIME[mime], matched.conforms(to: supertype) {
            self = matched
        } else {
            self = UTType(unchecked: "dyn.mime.\(mime)")
        }
    }

    public var preferredFilenameExtension: String? {
        Self.extensionMap[identifier]
    }

    public var preferredMIMEType: String? {
        Self.mimeMap[identifier]
    }

    public var isDeclared: Bool {
        !identifier.hasPrefix("dyn.")
    }

    public var isDynamic: Bool {
        identifier.hasPrefix("dyn.")
    }

    public var supertypes: Set<UTType> {
        var result: Set<UTType> = []
        var stack: [String] = Self.directSupertypes[identifier] ?? []
        while let current = stack.popLast() {
            let ut = UTType(unchecked: current)
            if result.insert(ut).inserted {
                stack.append(contentsOf: Self.directSupertypes[current] ?? [])
            }
        }
        return result
    }

    public func conforms(to type: UTType) -> Bool {
        if self == type { return true }
        return supertypes.contains(type)
    }

    // Standard UTTypes
    public static let item = UTType(unchecked: "public.item")
    public static let content = UTType(unchecked: "public.content")
    public static let data = UTType(unchecked: "public.data")
    public static let image = UTType(unchecked: "public.image")
    public static let jpeg = UTType(unchecked: "public.jpeg")
    public static let png = UTType(unchecked: "public.png")
    public static let heic = UTType(unchecked: "public.heic")
    public static let gif = UTType(unchecked: "com.compuserve.gif")
    public static let tiff = UTType(unchecked: "public.tiff")
    public static let webP = UTType(unchecked: "org.webmproject.webp")
    public static let svg = UTType(unchecked: "public.svg-image")
    public static let pdf = UTType(unchecked: "com.adobe.pdf")
    public static let text = UTType(unchecked: "public.text")
    public static let plainText = UTType(unchecked: "public.plain-text")
    public static let utf8PlainText = UTType(unchecked: "public.utf8-plain-text")
    public static let json = UTType(unchecked: "public.json")
    public static let html = UTType(unchecked: "public.html")
    public static let xml = UTType(unchecked: "public.xml")
    public static let url = UTType(unchecked: "public.url")
    public static let fileURL = UTType(unchecked: "public.file-url")
    public static let movie = UTType(unchecked: "public.movie")
    public static let mpeg4Movie = UTType(unchecked: "public.mpeg-4")
    public static let audio = UTType(unchecked: "public.audio")

    private static let directSupertypes: [String: [String]] = [
        "public.data": ["public.item"],
        "public.image": ["public.data", "public.content"],
        "public.jpeg": ["public.image"],
        "public.png": ["public.image"],
        "public.heic": ["public.image"],
        "com.compuserve.gif": ["public.image"],
        "public.tiff": ["public.image"],
        "org.webmproject.webp": ["public.image"],
        "public.svg-image": ["public.image", "public.xml"],
        "com.adobe.pdf": ["public.data", "public.content"],
        "public.text": ["public.data", "public.content"],
        "public.plain-text": ["public.text"],
        "public.utf8-plain-text": ["public.plain-text"],
        "public.json": ["public.text"],
        "public.html": ["public.text"],
        "public.xml": ["public.text"],
        "public.url": ["public.data"],
        "public.file-url": ["public.url"],
        "public.movie": ["public.data", "public.content"],
        "public.mpeg-4": ["public.movie"],
        "public.audio": ["public.data", "public.content"],
    ]

    private static let extensionMap: [String: String] = [
        "public.jpeg": "jpg",
        "public.png": "png",
        "public.heic": "heic",
        "com.compuserve.gif": "gif",
        "public.tiff": "tiff",
        "org.webmproject.webp": "webp",
        "public.svg-image": "svg",
        "com.adobe.pdf": "pdf",
        "public.plain-text": "txt",
        "public.utf8-plain-text": "txt",
        "public.json": "json",
        "public.html": "html",
        "public.xml": "xml",
        "public.mpeg-4": "mp4",
    ]

    private static let mimeMap: [String: String] = [
        "public.jpeg": "image/jpeg",
        "public.png": "image/png",
        "public.heic": "image/heic",
        "com.compuserve.gif": "image/gif",
        "public.tiff": "image/tiff",
        "org.webmproject.webp": "image/webp",
        "public.svg-image": "image/svg+xml",
        "com.adobe.pdf": "application/pdf",
        "public.plain-text": "text/plain",
        "public.utf8-plain-text": "text/plain",
        "public.json": "application/json",
        "public.html": "text/html",
        "public.xml": "application/xml",
        "public.mpeg-4": "video/mp4",
        "public.data": "application/octet-stream",
    ]

    private static let byExtension: [String: UTType] = [
        "jpg": .jpeg,
        "jpeg": .jpeg,
        "png": .png,
        "heic": .heic,
        "gif": .gif,
        "tif": .tiff,
        "tiff": .tiff,
        "webp": .webP,
        "svg": .svg,
        "pdf": .pdf,
        "txt": .plainText,
        "json": .json,
        "html": .html,
        "htm": .html,
        "xml": .xml,
        "mp4": .mpeg4Movie,
    ]

    private static let byMIME: [String: UTType] = [
        "image/jpeg": .jpeg,
        "image/png": .png,
        "image/heic": .heic,
        "image/gif": .gif,
        "image/tiff": .tiff,
        "image/webp": .webP,
        "image/svg+xml": .svg,
        "application/pdf": .pdf,
        "text/plain": .plainText,
        "application/json": .json,
        "text/html": .html,
        "application/xml": .xml,
        "video/mp4": .mpeg4Movie,
        "application/octet-stream": .data,
    ]
}
