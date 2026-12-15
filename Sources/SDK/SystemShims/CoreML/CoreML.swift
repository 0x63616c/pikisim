import Foundation
import PikiProtocol

// MARK: - MLComputeUnits & MLMultiArrayDataType

public enum MLComputeUnits: Int, Sendable, Hashable {
    case cpuOnly = 0
    case cpuAndGPU = 1
    case all = 2
    case cpuAndNeuralEngine = 3
}

public enum MLMultiArrayDataType: Int, Sendable, Hashable {
    case double = 0x10040
    case float64 = 0x10041
    case float32 = 0x10020
    case float16 = 0x10010
    case int32 = 0x20020

    internal var elementByteSize: Int {
        switch self {
        case .double, .float64: 8
        case .float32, .int32: 4
        case .float16: 2
        }
    }
}

// MARK: - MLModelConfiguration

open class MLModelConfiguration: NSObject, @unchecked Sendable {
    open var computeUnits: MLComputeUnits = .all
    open var allowLowPrecisionAccumulationOnGPU: Bool = false
    open var modelDisplayName: String?

    public override init() {
        super.init()
    }
}

// MARK: - MLMultiArray

public struct MLMultiArrayError: Error, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

open class MLMultiArray: NSObject, @unchecked Sendable {
    public let shape: [NSNumber]
    public let strides: [NSNumber]
    public let dataType: MLMultiArrayDataType
    public let count: Int
    private var storage: Data

    public init(shape: [NSNumber], dataType: MLMultiArrayDataType) throws {
        let dims = shape.map(\.intValue)
        guard !dims.isEmpty, dims.allSatisfy({ $0 >= 0 }) else {
            throw MLMultiArrayError("Invalid MLMultiArray shape")
        }
        var computedStrides = Array(repeating: 1, count: dims.count)
        if dims.count > 1 {
            for idx in stride(from: dims.count - 2, through: 0, by: -1) {
                computedStrides[idx] = computedStrides[idx + 1] * dims[idx + 1]
            }
        }
        let total = dims.reduce(1, *)
        self.shape = shape
        self.strides = computedStrides.map { NSNumber(value: $0) }
        self.dataType = dataType
        self.count = total
        self.storage = Data(count: total * dataType.elementByteSize)
        super.init()
    }

    public func withUnsafeBufferPointer<T, R>(
        ofType type: T.Type,
        _ body: (UnsafeBufferPointer<T>) throws -> R
    ) rethrows -> R {
        try storage.withUnsafeBytes { raw in
            let bound = raw.bindMemory(to: T.self)
            return try body(bound)
        }
    }

    public func withUnsafeMutableBufferPointer<T, R>(
        ofType type: T.Type,
        _ body: (UnsafeMutableBufferPointer<T>, [Int]) throws -> R
    ) rethrows -> R {
        let intStrides = strides.map(\.intValue)
        return try storage.withUnsafeMutableBytes { raw in
            let bound = raw.bindMemory(to: T.self)
            return try body(bound, intStrides)
        }
    }
}

// MARK: - MLFeatureValue & MLFeatureProvider

open class MLFeatureValue: NSObject, @unchecked Sendable {
    public let multiArrayValue: MLMultiArray?
    public let stringValue: String?
    public let int64Value: Int64
    public let doubleValue: Double

    public init(multiArray value: MLMultiArray) {
        self.multiArrayValue = value
        self.stringValue = nil
        self.int64Value = 0
        self.doubleValue = 0
        super.init()
    }

    public init(string value: String) {
        self.multiArrayValue = nil
        self.stringValue = value
        self.int64Value = 0
        self.doubleValue = 0
        super.init()
    }

    public init(int64 value: Int64) {
        self.multiArrayValue = nil
        self.stringValue = nil
        self.int64Value = value
        self.doubleValue = Double(value)
        super.init()
    }

    public init(double value: Double) {
        self.multiArrayValue = nil
        self.stringValue = nil
        self.int64Value = Int64(value)
        self.doubleValue = value
        super.init()
    }
}

public protocol MLFeatureProvider: AnyObject {
    var featureNames: Set<String> { get }
    func featureValue(for featureName: String) -> MLFeatureValue?
}

open class MLDictionaryFeatureProvider: NSObject, MLFeatureProvider, @unchecked Sendable {
    public let dictionary: [String: MLFeatureValue]

    public var featureNames: Set<String> {
        Set(dictionary.keys)
    }

    public init(dictionary: [String: Any]) throws {
        var mapped: [String: MLFeatureValue] = [:]
        for (k, v) in dictionary {
            if let fv = v as? MLFeatureValue {
                mapped[k] = fv
            } else if let arr = v as? MLMultiArray {
                mapped[k] = MLFeatureValue(multiArray: arr)
            } else if let str = v as? String {
                mapped[k] = MLFeatureValue(string: str)
            } else if let dbl = v as? Double {
                mapped[k] = MLFeatureValue(double: dbl)
            } else if let intVal = v as? Int {
                mapped[k] = MLFeatureValue(int64: Int64(intVal))
            }
        }
        self.dictionary = mapped
        super.init()
    }

    open func featureValue(for featureName: String) -> MLFeatureValue? {
        dictionary[featureName]
    }
}

// MARK: - MLModel

public struct MLModelError: Error, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

open class MLModel: NSObject, @unchecked Sendable {
    public let configuration: MLModelConfiguration
    public let modelURL: URL?

    public init(contentsOf url: URL, configuration: MLModelConfiguration = MLModelConfiguration()) throws {
        self.modelURL = url
        self.configuration = configuration
        super.init()
    }

    public static func load(
        contentsOf url: URL,
        configuration: MLModelConfiguration = MLModelConfiguration()
    ) async throws -> MLModel {
        try MLModel(contentsOf: url, configuration: configuration)
    }

    open func prediction(from input: any MLFeatureProvider) throws -> any MLFeatureProvider {
        // Produce an empty dictionary provider; callers expecting specific outputs handle UnexpectedModel cleanly.
        try MLDictionaryFeatureProvider(dictionary: [:])
    }

    open func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        try MLDictionaryFeatureProvider(dictionary: [:])
    }
}
