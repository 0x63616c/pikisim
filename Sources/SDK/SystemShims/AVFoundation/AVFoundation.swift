import Foundation
import PikiProtocol

// MARK: - AVMediaType & AVAuthorizationStatus

public struct AVMediaType: RawRepresentable, Hashable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let video = AVMediaType(rawValue: "vide")
    public static let audio = AVMediaType(rawValue: "soun")
    public static let muxed = AVMediaType(rawValue: "muxx")
    public static let text = AVMediaType(rawValue: "text")
    public static let metadata = AVMediaType(rawValue: "meta")
}

public enum AVAuthorizationStatus: Int, Sendable, Hashable {
    case notDetermined = 0
    case restricted = 1
    case denied = 2
    case authorized = 3
}

// MARK: - AVCaptureDevice

open class AVCaptureDevice: NSObject, @unchecked Sendable {
    public enum Position: Int, Sendable, Hashable {
        case unspecified = 0
        case back = 1
        case front = 2
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _simulatedHasVideoDevice: Bool = false
    nonisolated(unsafe) private static var _authorizationStatuses: [AVMediaType: AVAuthorizationStatus] = [
        .video: .denied,
        .audio: .denied,
    ]

    public static var simulatedHasVideoDevice: Bool {
        get { lock.withLock { _simulatedHasVideoDevice } }
        set { lock.withLock { _simulatedHasVideoDevice = newValue } }
    }

    public static func setSimulatedAuthorizationStatus(_ status: AVAuthorizationStatus, for mediaType: AVMediaType) {
        lock.withLock { _authorizationStatuses[mediaType] = status }
    }

    public let uniqueID: String
    public let localizedName: String
    public let position: Position

    public init(uniqueID: String = "piki-camera-0", localizedName: String = "Piki Virtual Camera", position: Position = .back) {
        self.uniqueID = uniqueID
        self.localizedName = localizedName
        self.position = position
        super.init()
    }

    public static func `default`(for mediaType: AVMediaType) -> AVCaptureDevice? {
        if mediaType == .video {
            return simulatedHasVideoDevice ? AVCaptureDevice() : nil
        }
        return nil
    }

    public static func authorizationStatus(for mediaType: AVMediaType) -> AVAuthorizationStatus {
        lock.withLock { _authorizationStatuses[mediaType] ?? .notDetermined }
    }

    public static func requestAccess(for mediaType: AVMediaType) async -> Bool {
        lock.withLock {
            let current = _authorizationStatuses[mediaType] ?? .notDetermined
            if current == .authorized { return true }
            if current == .notDetermined {
                let granted = _simulatedHasVideoDevice
                _authorizationStatuses[mediaType] = granted ? .authorized : .denied
                return granted
            }
            return false
        }
    }

    public static func requestAccess(
        for mediaType: AVMediaType,
        completionHandler handler: @escaping @Sendable (Bool) -> Void
    ) {
        Task {
            let granted = await requestAccess(for: mediaType)
            handler(granted)
        }
    }
}

// MARK: - AVCaptureSession & Photo Output

open class AVCaptureInput: NSObject, @unchecked Sendable {}

open class AVCaptureDeviceInput: AVCaptureInput, @unchecked Sendable {
    public let device: AVCaptureDevice

    public init(device: AVCaptureDevice) throws {
        self.device = device
        super.init()
    }
}

open class AVCaptureOutput: NSObject, @unchecked Sendable {}

open class AVCaptureSession: NSObject, @unchecked Sendable {
    public struct Preset: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let photo = Preset(rawValue: "AVCaptureSessionPresetPhoto")
        public static let high = Preset(rawValue: "AVCaptureSessionPresetHigh")
    }

    private let lock = NSLock()
    private var _isRunning: Bool = false
    private var _inputs: [AVCaptureInput] = []
    private var _outputs: [AVCaptureOutput] = []

    open var sessionPreset: Preset = .photo
    open var isRunning: Bool { lock.withLock { _isRunning } }
    open var inputs: [AVCaptureInput] { lock.withLock { _inputs } }
    open var outputs: [AVCaptureOutput] { lock.withLock { _outputs } }

    open func beginConfiguration() {}
    open func commitConfiguration() {}

    open func canAddInput(_ input: AVCaptureInput) -> Bool { true }
    open func addInput(_ input: AVCaptureInput) {
        lock.withLock { _inputs.append(input) }
    }
    open func removeInput(_ input: AVCaptureInput) {
        lock.withLock { _inputs.removeAll { $0 === input } }
    }

    open func canAddOutput(_ output: AVCaptureOutput) -> Bool { true }
    open func addOutput(_ output: AVCaptureOutput) {
        lock.withLock { _outputs.append(output) }
    }
    open func removeOutput(_ output: AVCaptureOutput) {
        lock.withLock { _outputs.removeAll { $0 === output } }
    }

    open func startRunning() {
        lock.withLock { _isRunning = true }
    }

    open func stopRunning() {
        lock.withLock { _isRunning = false }
    }
}

open class AVCapturePhotoSettings: NSObject, @unchecked Sendable {
    public override init() {
        super.init()
    }
}

open class AVCapturePhoto: NSObject, @unchecked Sendable {
    private let data: Data?

    public init(data: Data? = nil) {
        self.data = data
        super.init()
    }

    open func fileDataRepresentation() -> Data? {
        data
    }
}

public protocol AVCapturePhotoCaptureDelegate: NSObjectProtocol {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: (any Error)?
    )
}

public extension AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: (any Error)?
    ) {}
}

open class AVCapturePhotoOutput: AVCaptureOutput, @unchecked Sendable {
    public override init() {
        super.init()
    }

    open func capturePhoto(
        with settings: AVCapturePhotoSettings,
        delegate: any AVCapturePhotoCaptureDelegate
    ) {
        delegate.photoOutput(self, didFinishProcessingPhoto: AVCapturePhoto(), error: nil)
    }
}
