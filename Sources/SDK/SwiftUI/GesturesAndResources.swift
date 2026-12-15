import Foundation
import PikiProtocol
import PikiRuntime
#if canImport(CoreGraphics)
import CoreGraphics
#elseif PIKI_SDK_BUILD
import CoreGraphics
#else
import PikiCoreGraphics
#endif

#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

#if canImport(Combine)
import Combine
#endif

// MARK: - ImageResource & ColorResource

public struct ImageResource: Hashable, Sendable {
    public let name: String
    public let bundle: Bundle

    public init(name: String, bundle: Bundle) {
        self.name = name
        self.bundle = bundle
    }

    public static func == (lhs: ImageResource, rhs: ImageResource) -> Bool {
        lhs.name == rhs.name && lhs.bundle.bundlePath == rhs.bundle.bundlePath
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(bundle.bundlePath)
    }
}

public struct ColorResource: Hashable, Sendable {
    public let name: String
    public let bundle: Bundle

    public init(name: String, bundle: Bundle) {
        self.name = name
        self.bundle = bundle
    }

    public static func == (lhs: ColorResource, rhs: ColorResource) -> Bool {
        lhs.name == rhs.name && lhs.bundle.bundlePath == rhs.bundle.bundlePath
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(bundle.bundlePath)
    }
}

public extension Image {
    init(_ resource: ImageResource) {
        self.init(resource.name, bundle: resource.bundle)
    }

    init(decorative resource: ImageResource) {
        self.init(decorative: resource.name, bundle: resource.bundle)
    }
}

public extension Color {
    init(_ resource: ColorResource) {
        self.init(resource.name, bundle: resource.bundle)
    }
}

// MARK: - GestureMask & Gesture Protocol

public struct GestureMask: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let none: GestureMask = []
    public static let gesture = GestureMask(rawValue: 1 << 0)
    public static let subviews = GestureMask(rawValue: 1 << 1)
    public static let all: GestureMask = [.gesture, .subviews]
}

public protocol Gesture<Value> {
    associatedtype Value
    associatedtype Body: Gesture = Never
    var body: Self.Body { get }
}

extension Never: Gesture {
    public typealias Value = Never
}

public struct _ChangedGesture<Base: Gesture>: Gesture {
    public typealias Value = Base.Value
    public typealias Body = Never
    public let base: Base
    public let action: (Base.Value) -> Void
    public var body: Never { fatalError() }
}

public struct _EndedGesture<Base: Gesture>: Gesture {
    public typealias Value = Base.Value
    public typealias Body = Never
    public let base: Base
    public let action: (Base.Value) -> Void
    public var body: Never { fatalError() }
}

public struct _UpdatingGesture<Base: Gesture, State>: Gesture {
    public typealias Value = Base.Value
    public typealias Body = Never
    public let base: Base
    public let state: GestureState<State>
    public let updateBody: (Base.Value, inout State, inout Transaction) -> Void
    public var body: Never { fatalError() }
}

public struct SimultaneousGesture<First: Gesture, Second: Gesture>: Gesture {
    public struct Value {
        public var first: First.Value?
        public var second: Second.Value?
        public init(first: First.Value? = nil, second: Second.Value? = nil) {
            self.first = first
            self.second = second
        }
    }
    public typealias Body = Never
    public let first: First
    public let second: Second

    public init(_ first: First, _ second: Second) {
        self.first = first
        self.second = second
    }

    public var body: Never { fatalError() }
}

public struct SequenceGesture<First: Gesture, Second: Gesture>: Gesture {
    public enum Value {
        case first(First.Value)
        case second(First.Value, Second.Value?)
    }
    public typealias Body = Never
    public let first: First
    public let second: Second

    public init(_ first: First, _ second: Second) {
        self.first = first
        self.second = second
    }

    public var body: Never { fatalError() }
}

public struct ExclusiveGesture<First: Gesture, Second: Gesture>: Gesture {
    public enum Value {
        case first(First.Value)
        case second(Second.Value)
    }
    public typealias Body = Never
    public let first: First
    public let second: Second

    public init(_ first: First, _ second: Second) {
        self.first = first
        self.second = second
    }

    public var body: Never { fatalError() }
}

public extension Gesture {
    func onChanged(_ action: @escaping (Self.Value) -> Void) -> _ChangedGesture<Self> {
        _ChangedGesture(base: self, action: action)
    }

    func onEnded(_ action: @escaping (Self.Value) -> Void) -> _EndedGesture<Self> {
        _EndedGesture(base: self, action: action)
    }

    func onEnded(_ action: @escaping () -> Void) -> _EndedGesture<Self> where Self.Value == Void {
        _EndedGesture(base: self, action: { _ in action() })
    }

    func updating<State>(
        _ state: GestureState<State>,
        body: @escaping (Self.Value, inout State, inout Transaction) -> Void
    ) -> _UpdatingGesture<Self, State> {
        _UpdatingGesture(base: self, state: state, updateBody: body)
    }

    func simultaneously<Other: Gesture>(with other: Other) -> SimultaneousGesture<Self, Other> {
        SimultaneousGesture(self, other)
    }

    func sequenced<Other: Gesture>(before other: Other) -> SequenceGesture<Self, Other> {
        SequenceGesture(self, other)
    }

    func exclusively<Other: Gesture>(before other: Other) -> ExclusiveGesture<Self, Other> {
        ExclusiveGesture(self, other)
    }
}

// MARK: - Concrete Gestures

public struct TapGesture: Gesture, Equatable, Sendable {
    public typealias Value = Void
    public typealias Body = Never
    public var count: Int

    public init(count: Int = 1) {
        self.count = count
    }

    public var body: Never { fatalError() }
}

public struct LongPressGesture: Gesture, Equatable, Sendable {
    public typealias Value = Bool
    public typealias Body = Never
    public var minimumDuration: Double
    public var maximumDistance: CGFloat

    public init(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10) {
        self.minimumDuration = minimumDuration
        self.maximumDistance = maximumDistance
    }

    public var body: Never { fatalError() }
}

public struct DragGesture: Gesture {
    public struct Value: Equatable, Sendable {
        public var time: Date
        public var location: CGPoint
        public var startLocation: CGPoint
        public var translation: CGSize
        public var velocity: CGSize
        public var predictedEndLocation: CGPoint
        public var predictedEndTranslation: CGSize

        public init(
            time: Date = Date(),
            location: CGPoint = .zero,
            startLocation: CGPoint = .zero,
            translation: CGSize = .zero,
            velocity: CGSize = .zero,
            predictedEndLocation: CGPoint = .zero,
            predictedEndTranslation: CGSize = .zero
        ) {
            self.time = time
            self.location = location
            self.startLocation = startLocation
            self.translation = translation
            self.velocity = velocity
            self.predictedEndLocation = predictedEndLocation
            self.predictedEndTranslation = predictedEndTranslation
        }
    }

    public typealias Body = Never
    public var minimumDistance: CGFloat
    public var coordinateSpace: CoordinateSpace

    public init(minimumDistance: CGFloat = 10, coordinateSpace: CoordinateSpace = .local) {
        self.minimumDistance = minimumDistance
        self.coordinateSpace = coordinateSpace
    }

    public init(minimumDistance: CGFloat = 10, coordinateSpace: some CoordinateSpaceProtocol) {
        self.minimumDistance = minimumDistance
        self.coordinateSpace = coordinateSpace.coordinateSpace
    }

    public var body: Never { fatalError() }
}

public struct MagnifyGesture: Gesture, Sendable {
    public struct Value: Equatable, Sendable {
        public var time: Date
        public var magnification: CGFloat
        public var velocity: CGFloat
        public var startAnchor: UnitPoint
        public var startLocation: CGPoint

        public init(
            time: Date = Date(),
            magnification: CGFloat = 1,
            velocity: CGFloat = 0,
            startAnchor: UnitPoint = .center,
            startLocation: CGPoint = .zero
        ) {
            self.time = time
            self.magnification = magnification
            self.velocity = velocity
            self.startAnchor = startAnchor
            self.startLocation = startLocation
        }
    }

    public typealias Body = Never
    public var minimumScaleDelta: CGFloat

    public init(minimumScaleDelta: CGFloat = 0.01) {
        self.minimumScaleDelta = minimumScaleDelta
    }

    public var body: Never { fatalError() }
}

public struct MagnificationGesture: Gesture, Sendable {
    public typealias Value = CGFloat
    public typealias Body = Never
    public var minimumScaleDelta: CGFloat

    public init(minimumScaleDelta: CGFloat = 0.01) {
        self.minimumScaleDelta = minimumScaleDelta
    }

    public var body: Never { fatalError() }
}

public struct RotateGesture: Gesture, Sendable {
    public struct Value: Equatable, Sendable {
        public var time: Date
        public var rotation: Angle
        public var velocity: Angle
        public var startAnchor: UnitPoint
        public var startLocation: CGPoint

        public init(
            time: Date = Date(),
            rotation: Angle = .zero,
            velocity: Angle = .zero,
            startAnchor: UnitPoint = .center,
            startLocation: CGPoint = .zero
        ) {
            self.time = time
            self.rotation = rotation
            self.velocity = velocity
            self.startAnchor = startAnchor
            self.startLocation = startLocation
        }
    }

    public typealias Body = Never
    public var minimumAngleDelta: Angle

    public init(minimumAngleDelta: Angle = .degrees(1)) {
        self.minimumAngleDelta = minimumAngleDelta
    }

    public var body: Never { fatalError() }
}

// MARK: - UIGestureRecognizerRepresentable

@MainActor
public struct UIGestureRecognizerRepresentableContext<Representable: UIGestureRecognizerRepresentable> {
    public let coordinator: Representable.Coordinator
    public let converter: CoordinateSpaceConverter
    public let environment: EnvironmentValues
    public let transaction: Transaction

    public init(
        coordinator: Representable.Coordinator,
        converter: CoordinateSpaceConverter = CoordinateSpaceConverter(),
        environment: EnvironmentValues = EnvironmentValues(),
        transaction: Transaction = Transaction()
    ) {
        self.coordinator = coordinator
        self.converter = converter
        self.environment = environment
        self.transaction = transaction
    }
}

@MainActor
public protocol UIGestureRecognizerRepresentable {
    associatedtype UIGestureRecognizerType: UIGestureRecognizer
    associatedtype Coordinator = Void
    typealias Context = UIGestureRecognizerRepresentableContext<Self>

    func makeUIGestureRecognizer(context: Context) -> UIGestureRecognizerType
    func updateUIGestureRecognizer(_ recognizer: UIGestureRecognizerType, context: Context)
    func handleUIGestureRecognizerAction(_ recognizer: UIGestureRecognizerType, context: Context)
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator
    static func dismantleUIGestureRecognizer(_ recognizer: UIGestureRecognizerType, coordinator: Coordinator)
}

@MainActor
public extension UIGestureRecognizerRepresentable {
    func updateUIGestureRecognizer(_ recognizer: UIGestureRecognizerType, context: Context) {}
    func handleUIGestureRecognizerAction(_ recognizer: UIGestureRecognizerType, context: Context) {}
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Void where Coordinator == Void { () }
    static func dismantleUIGestureRecognizer(_ recognizer: UIGestureRecognizerType, coordinator: Coordinator) {}
}

// MARK: - Gesture View Modifiers

public extension View {
    func gesture<T: Gesture>(_ gesture: T, including mask: GestureMask = .all) -> some View {
        self
    }

    func gesture<T: Gesture>(_ gesture: T, name: String? = nil, isEnabled: Bool) -> some View {
        self
    }

    func gesture<R: UIGestureRecognizerRepresentable>(_ representable: R, including mask: GestureMask = .all) -> some View {
        self
    }

    func gesture<R: UIGestureRecognizerRepresentable>(_ representable: R, isEnabled: Bool) -> some View {
        self
    }

    func simultaneousGesture<T: Gesture>(_ gesture: T, including mask: GestureMask = .all) -> some View {
        self
    }

    func simultaneousGesture<T: Gesture>(_ gesture: T, isEnabled: Bool) -> some View {
        self
    }

    func highPriorityGesture<T: Gesture>(_ gesture: T, including mask: GestureMask = .all) -> some View {
        self
    }

    func highPriorityGesture<T: Gesture>(_ gesture: T, isEnabled: Bool) -> some View {
        self
    }
}

// MARK: - PikiPublisher & NotificationCenter.publisher(for:) & .onReceive

public protocol PikiPublisher {
    associatedtype Output
    associatedtype Failure: Error
    func _pikiSubscribe(_ handler: @escaping (Output) -> Void) -> AnyObject
}

public struct PikiNotificationPublisher: PikiPublisher {
    public typealias Output = Notification
    public typealias Failure = Never

    public let center: NotificationCenter
    public let name: Notification.Name
    public let object: AnyObject?

    public init(center: NotificationCenter, name: Notification.Name, object: AnyObject? = nil) {
        self.center = center
        self.name = name
        self.object = object
    }

    public func _pikiSubscribe(_ handler: @escaping (Notification) -> Void) -> AnyObject {
        final class Box: @unchecked Sendable {
            let fn: (Notification) -> Void
            init(_ fn: @escaping (Notification) -> Void) { self.fn = fn }
        }
        let box = Box(handler)
        let token = center.addObserver(forName: name, object: object, queue: nil) { note in
            box.fn(note)
        }
        return _PikiNotificationToken(center: center, token: token)
    }
}

private final class _PikiNotificationToken: @unchecked Sendable {
    private let center: NotificationCenter
    private let token: NSObjectProtocol

    init(center: NotificationCenter, token: NSObjectProtocol) {
        self.center = center
        self.token = token
    }

    deinit {
        center.removeObserver(token)
    }
}

#if !canImport(Combine)
public extension NotificationCenter {
    func publisher(for name: Notification.Name, object: AnyObject? = nil) -> PikiNotificationPublisher {
        PikiNotificationPublisher(center: self, name: name, object: object)
    }
}
#endif

public extension View {
    func onReceive<P: PikiPublisher>(
        _ publisher: P,
        perform action: @escaping (P.Output) -> Void
    ) -> some View where P.Failure == Never {
        _PikiModifierView(content: self) { context, path, renderChild in
            let tokenKey = "\(path):onReceive"
            _ = context.stateStore.readOrInit(key: tokenKey) {
                publisher._pikiSubscribe(action)
            }
            return renderChild()
        }
    }

    #if canImport(Combine)
    func onReceive<P: Combine.Publisher>(
        _ publisher: P,
        perform action: @escaping (P.Output) -> Void
    ) -> some View where P.Failure == Never {
        _PikiModifierView(content: self) { context, path, renderChild in
            let tokenKey = "\(path):onReceiveCombine"
            _ = context.stateStore.readOrInit(key: tokenKey) {
                publisher.sink(receiveValue: action)
            }
            return renderChild()
        }
    }
    #endif
}
