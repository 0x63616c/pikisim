import Foundation
import PikiProtocol
#if PIKI_SDK_BUILD
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#else
import PikiUIKit
#endif

// MARK: - PhotosPickerFilter

public struct PhotosPickerFilter: Hashable, Sendable {
    public let kind: String

    private init(kind: String) {
        self.kind = kind
    }

    public static let images = PhotosPickerFilter(kind: "images")
    public static let videos = PhotosPickerFilter(kind: "videos")
    public static let livePhotos = PhotosPickerFilter(kind: "livePhotos")
    public static let screenshots = PhotosPickerFilter(kind: "screenshots")
    public static let bursts = PhotosPickerFilter(kind: "bursts")
    public static let panoramas = PhotosPickerFilter(kind: "panoramas")
    public static let depthEffectPhotos = PhotosPickerFilter(kind: "depthEffectPhotos")
    public static let screenRecordings = PhotosPickerFilter(kind: "screenRecordings")

    public static func any(of subfilters: [PhotosPickerFilter]) -> PhotosPickerFilter {
        PhotosPickerFilter(kind: "any(" + subfilters.map(\.kind).joined(separator: ",") + ")")
    }

    public static func all(of subfilters: [PhotosPickerFilter]) -> PhotosPickerFilter {
        PhotosPickerFilter(kind: "all(" + subfilters.map(\.kind).joined(separator: ",") + ")")
    }

    public static func not(_ subfilter: PhotosPickerFilter) -> PhotosPickerFilter {
        PhotosPickerFilter(kind: "not(\(subfilter.kind))")
    }
}

// MARK: - PhotosPickerItem

public struct PhotosPickerItem: Hashable, Sendable {
    public let itemIdentifier: String?
    public let supportedContentTypes: [UTType]
    private let backingData: Data?

    public init(
        itemIdentifier: String? = UUID().uuidString,
        supportedContentTypes: [UTType] = [.jpeg, .png, .image],
        data: Data? = nil
    ) {
        self.itemIdentifier = itemIdentifier
        self.supportedContentTypes = supportedContentTypes
        self.backingData = data
    }

    public func loadTransferable<T>(type: T.Type) async throws -> T? {
        if type == Data.self {
            if let backingData { return backingData as? T }
            if let injected = PikiInjectedPhotosStore.shared.latestPhotoData() {
                return injected as? T
            }
            return nil
        }
        return nil
    }
}

/// Thread-safe store for simulator-injected photos (`piki device photo ...`).
public final class PikiInjectedPhotosStore: @unchecked Sendable {
    public static let shared = PikiInjectedPhotosStore()

    private let lock = NSLock()
    private var photos: [Data] = []

    public init() {}

    public func inject(data: Data) {
        lock.withLock { photos.append(data) }
    }

    public func inject(filePath: String) throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: filePath))
        inject(data: data)
    }

    public func latestPhotoData() -> Data? {
        lock.withLock { photos.last }
    }

    public func allPhotoData() -> [Data] {
        lock.withLock { photos }
    }

    public func clear() {
        lock.withLock { photos.removeAll() }
    }
}

// MARK: - PHPickerConfiguration, PHPickerResult, PHPickerViewController

public struct PHPickerFilter: Hashable, Sendable {
    public let kind: String

    private init(kind: String) { self.kind = kind }

    public static let images = PHPickerFilter(kind: "images")
    public static let videos = PHPickerFilter(kind: "videos")
    public static let livePhotos = PHPickerFilter(kind: "livePhotos")

    public static func any(of subfilters: [PHPickerFilter]) -> PHPickerFilter {
        PHPickerFilter(kind: "any(" + subfilters.map(\.kind).joined(separator: ",") + ")")
    }
}

public struct PHPickerConfiguration: Sendable {
    public var selectionLimit: Int = 1
    public var filter: PHPickerFilter?
    public var preselectedAssetIdentifiers: [String] = []

    public init() {}
}

#if !canImport(Darwin)
open class NSItemProvider: NSObject, @unchecked Sendable {
    public override init() { super.init() }
}
#endif

public struct PHPickerResult: @unchecked Sendable {
    public let itemProvider: NSItemProvider
    public let assetIdentifier: String?

    public init(itemProvider: NSItemProvider = NSItemProvider(), assetIdentifier: String? = nil) {
        self.itemProvider = itemProvider
        self.assetIdentifier = assetIdentifier
    }
}

@MainActor
public protocol PHPickerViewControllerDelegate: AnyObject {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult])
}

@MainActor
open class PHPickerViewController: UIViewController {
    public let configuration: PHPickerConfiguration
    open weak var delegate: (any PHPickerViewControllerDelegate)?

    public init(configuration: PHPickerConfiguration) {
        self.configuration = configuration
        super.init(nibName: nil, bundle: nil)
    }

    public required init?(coder: NSCoder) {
        self.configuration = PHPickerConfiguration()
        super.init(coder: coder)
    }
}

// MARK: - SwiftUI PhotosPicker Integration

public struct PhotosPickerSelectionBehavior: Hashable, Sendable {
    public let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let `default` = PhotosPickerSelectionBehavior("default")
    public static let ordered = PhotosPickerSelectionBehavior("ordered")
    public static let continuous = PhotosPickerSelectionBehavior("continuous")
    public static let continuousAndOrdered = PhotosPickerSelectionBehavior("continuousAndOrdered")
}

#if PIKI_SDK_BUILD
public extension View {
    func photosPicker(
        isPresented: Binding<Bool>,
        selection: Binding<PhotosPickerItem?>,
        matching filter: PhotosPickerFilter? = nil,
        preferredItemEncoding: Any? = nil
    ) -> some View {
        self
    }

    func photosPicker(
        isPresented: Binding<Bool>,
        selection: Binding<[PhotosPickerItem]>,
        maxSelectionCount: Int? = nil,
        selectionBehavior: PhotosPickerSelectionBehavior = .default,
        matching filter: PhotosPickerFilter? = nil,
        preferredItemEncoding: Any? = nil
    ) -> some View {
        self
    }
}
#endif
