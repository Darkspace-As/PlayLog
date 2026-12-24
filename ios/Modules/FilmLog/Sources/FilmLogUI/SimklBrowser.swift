#if os(iOS)
import SwiftUI
import AuthenticationServices
import FilmLogCore

@MainActor final class SimklBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    weak var window: UIWindow?
    private var active: UIWindow?
    private var session: ASWebAuthenticationSession?
    private var continuation: CheckedContinuation<URL, Error>?
    private var current: UUID?
    private var deadline: Task<Void, Never>?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // The initiating window is held for the lifetime of this session.
        active ?? window ?? UIWindow()
    }

    func open(_ url: URL) async throws -> URL {
        guard let window, session == nil, window.windowScene?.activationState == .foregroundActive else {
            throw SimklFailure.unavailable
        }
        try Task.checkCancellation()
        let id = UUID()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { reply in
                current = id
                continuation = reply
                active = window
                let handler: ASWebAuthenticationSession.CompletionHandler = { [weak self] callback, error in
                    Task { @MainActor in
                        if let callback, error == nil { self?.finish(id, .success(callback)) }
                        else { self?.finish(id, .failure(CancellationError())) }
                    }
                }
                let browser: ASWebAuthenticationSession
                if #available(iOS 17.4, *) {
                    browser = ASWebAuthenticationSession(url: url, callback: .customScheme(SimklOAuth.callbackScheme),
                                                         completionHandler: handler)
                } else {
                    browser = ASWebAuthenticationSession(url: url, callbackURLScheme: SimklOAuth.callbackScheme,
                                                         completionHandler: handler)
                }
                browser.presentationContextProvider = self
                browser.prefersEphemeralWebBrowserSession = true
                session = browser
                guard browser.start() else { finish(id, .failure(SimklFailure.unavailable)); return }
                deadline = Task { @MainActor [weak self] in
                    do { try await Task.sleep(nanoseconds: 600_000_000_000) } catch { return }
                    self?.finish(id, .failure(SimklFailure.expired), cancel: true)
                }
            }
        }, onCancel: { [weak self] in
            Task { @MainActor in self?.finish(id, .failure(CancellationError()), cancel: true) }
        })
    }

    private func finish(_ id: UUID, _ result: Result<URL, Error>, cancel: Bool = false) {
        guard current == id else { return }
        current = nil
        deadline?.cancel()
        deadline = nil
        if cancel { session?.cancel() }
        session = nil
        active = nil
        let reply = continuation
        continuation = nil
        reply?.resume(with: result)
    }
}

struct SimklWindowAnchor: UIViewRepresentable {
    let browser: SimklBrowser
    final class Probe: UIView {
        weak var browser: SimklBrowser?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            browser?.window = window
        }
    }
    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.browser = browser
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Probe, context: Context) { browser.window = view.window }
}
#endif
