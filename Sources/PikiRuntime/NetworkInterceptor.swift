import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import PikiProtocol

/// Intercepts URLSession HTTP/HTTPS requests in simulated apps to:
/// 1. Record method, URL, status code, duration, and errors into `PikiNetworkStore.shared`
///    (visible via `piki network` and the Web UI Network tab).
/// 2. Enforce simulated offline mode (`PikiDeviceStateStore.shared.isOffline`) by failing
///    requests with `URLError(.notConnectedToInternet)`.
private final class WeakProtocolRef: @unchecked Sendable {
    weak var value: PikiNetworkInterceptor?
    init(_ value: PikiNetworkInterceptor) { self.value = value }
}

public final class PikiNetworkInterceptor: URLProtocol {
    private static let handledHeader = "X-Piki-Intercepted"
    private var forwardTask: URLSessionDataTask?

    private static let passthroughSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = config.protocolClasses?.filter { $0 != PikiNetworkInterceptor.self }
        return URLSession(configuration: config)
    }()

    public static func register() {
        _ = URLProtocol.registerClass(PikiNetworkInterceptor.self)
    }

    public override class func canInit(with request: URLRequest) -> Bool {
        guard let scheme = request.url?.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            return false
        }
        return request.value(forHTTPHeaderField: handledHeader) == nil
    }

    public override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    public override func startLoading() {
        let method = request.httpMethod ?? "GET"
        let urlString = request.url?.absoluteString ?? ""
        let start = Date()

        if PikiDeviceStateStore.shared.isOffline {
            let err = URLError(.notConnectedToInternet)
            PikiNetworkStore.shared.record(
                method: method,
                url: urlString,
                statusCode: nil,
                durationMs: 0,
                error: "Simulated offline mode (notConnectedToInternet)"
            )
            client?.urlProtocol(self, didFailWithError: err)
            return
        }

        var forwarded = request
        forwarded.setValue("1", forHTTPHeaderField: Self.handledHeader)

        let weakRef = WeakProtocolRef(self)
        let task = Self.passthroughSession.dataTask(with: forwarded) { data, response, error in
            guard let proto = weakRef.value else { return }
            let elapsedMs = Date().timeIntervalSince(start) * 1000.0
            let statusCode = (response as? HTTPURLResponse)?.statusCode
            PikiNetworkStore.shared.record(
                method: method,
                url: urlString,
                statusCode: statusCode,
                durationMs: elapsedMs,
                error: error?.localizedDescription
            )
            if let error {
                proto.client?.urlProtocol(proto, didFailWithError: error)
                return
            }
            if let response {
                proto.client?.urlProtocol(proto, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            if let data {
                proto.client?.urlProtocol(proto, didLoad: data)
            }
            proto.client?.urlProtocolDidFinishLoading(proto)
        }
        forwardTask = task
        task.resume()
    }

    public override func stopLoading() {
        forwardTask?.cancel()
        forwardTask = nil
    }
}
