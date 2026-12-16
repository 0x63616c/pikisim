import Foundation
import PikiProtocol
import PikiRuntime
#if PIKI_SDK_BUILD
import UIKit
public typealias UIHostingController = UIKit.UIHostingController
public typealias UIImage = UIKit.UIImage
#else
import PikiUIKit
public typealias UIHostingController = PikiUIKit.UIHostingController
public typealias UIImage = PikiUIKit.UIImage
#endif

@MainActor
public extension UIHostingController where Content: View {
    func sizeThatFits(in size: CGSize) -> CGSize {
        let context = RenderContext(
            stateStore: StateStore(),
            host: nil,
            device: .iPhone16Pro,
            colorScheme: .light
        )
        let node = pikiRenderView(rootView, context: context, path: "hosting")
        let proposedW: Double? = size.width.isFinite ? Double(size.width) : nil
        let proposedH: Double? = size.height.isFinite ? Double(size.height) : nil
        let measured = LayoutEngine().measure(node, proposed: PikiRuntime.ProposedViewSize(width: proposedW, height: proposedH))
        return CGSize(width: measured.width, height: measured.height)
    }
}

// MARK: - Scene & WindowGroup

public protocol Scene {
    associatedtype Body: Scene
    @SceneBuilder var body: Self.Body { get }
}

extension Never: Scene {}

protocol _PikiSceneRenderable {
    func _pikiRenderScene(context: RenderContext, path: String) -> RenderNode
}

public struct WindowGroup<Content: View>: Scene, _PikiSceneRenderable {
    public typealias Body = Never
    public let title: String?
    public let id: String?
    public let content: () -> Content

    public init(@ViewBuilder content: @escaping () -> Content) {
        self.title = nil
        self.id = nil
        self.content = content
    }

    public init(_ title: String, id: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.id = id
        self.content = content
    }

    public init(id: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = nil
        self.id = id
        self.content = content
    }

    public var body: Never { fatalError() }

    func _pikiRenderScene(context: RenderContext, path: String) -> RenderNode {
        pikiRenderView(content(), context: context, path: path)
    }
}

public struct _TupleScene<T>: Scene, _PikiSceneRenderable {
    public typealias Body = Never
    public let value: T
    private let renderFirst: (RenderContext, String) -> RenderNode

    init(value: T, renderFirst: @escaping (RenderContext, String) -> RenderNode) {
        self.value = value
        self.renderFirst = renderFirst
    }

    public var body: Never { fatalError() }

    func _pikiRenderScene(context: RenderContext, path: String) -> RenderNode {
        renderFirst(context, path)
    }
}

@resultBuilder
public struct SceneBuilder {
    public static func buildBlock<Content: Scene>(_ content: Content) -> Content {
        content
    }

    public static func buildBlock<C0: Scene, C1: Scene>(_ c0: C0, _ c1: C1) -> _TupleScene<(C0, C1)> {
        _TupleScene(value: (c0, c1)) { context, path in
            pikiRenderScene(c0, context: context, path: path)
        }
    }
}

func pikiRenderScene<S: Scene>(_ scene: S, context: RenderContext, path: String) -> RenderNode {
    if let renderable = scene as? _PikiSceneRenderable {
        return renderable._pikiRenderScene(context: context, path: path)
    }
    context.installProperties(of: scene, at: "\(path)/scene")
    return pikiRenderScene(scene.body, context: context, path: path)
}

// MARK: - App Protocol & Entry Point

public protocol App {
    associatedtype Body: Scene
    init()
    @SceneBuilder var body: Self.Body { get }
}

private func pikiSyncUIKitHostTraits(from ctx: RenderContext) {
    UITraitCollection.current = UITraitCollection(
        userInterfaceStyle: ctx.colorScheme == .dark ? .dark : .light,
        userInterfaceIdiom: ctx.device.id.hasPrefix("ipad") ? .pad : .phone,
        displayScale: CGFloat(ctx.device.scale),
        verticalBarEdge: ctx.device.isFoldable ? .trailing : .unspecified
    )
    UIScreen.pikiUpdateMain(width: ctx.device.width, height: ctx.device.height, scale: ctx.device.scale)
}

extension App {
    public static func main() {
        let appName = String(describing: Self.self)
        var cachedApp: Self? = nil
        PikiRuntimeHost.run(appName: appName) {
            guard let ctx = RenderContext.current else {
                return RenderNode(path: "root", kind: .empty)
            }
            pikiSyncUIKitHostTraits(from: ctx)
            let app: Self
            if let existing = cachedApp {
                app = existing
            } else {
                let created = Self()
                cachedApp = created
                app = created
            }
            ctx.installProperties(of: app, at: "app")
            return pikiRenderScene(app.body, context: ctx, path: "root")
        }
    }
}

/// Mounts any `SwiftUI.App` type inside a `ViewHost` without calling `main()` (ideal for tests).
public func pikiMakeAppHost<A: App>(
    _ appType: A.Type,
    device: DeviceProfile = .iPhone16Pro,
    colorScheme: ColorSchemeMode = .light,
    includeDeviceChrome: Bool = true,
    syncDeviceStore: Bool = false,
    stateStore: StateStore = StateStore()
) -> ViewHost {
    var cachedApp: A? = nil
    return ViewHost(
        appName: String(describing: appType),
        device: device,
        colorScheme: colorScheme,
        includeDeviceChrome: includeDeviceChrome,
        syncDeviceStore: syncDeviceStore,
        stateStore: stateStore,
        rootBuilder: {
            guard let ctx = RenderContext.current else {
                return RenderNode(path: "root", kind: .empty)
            }
            pikiSyncUIKitHostTraits(from: ctx)
            let app: A
            if let existing = cachedApp {
                app = existing
            } else {
                let created = A()
                cachedApp = created
                app = created
            }
            ctx.installProperties(of: app, at: "app")
            return pikiRenderScene(app.body, context: ctx, path: "root")
        }
    )
}
