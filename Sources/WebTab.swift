import SwiftUI
import WebKit
import AppKit

/// Suffixe Safari ajouté à l'agent utilisateur natif : certains sites (WhatsApp, Google,
/// Airbnb) refusent les navigateurs intégrés qu'ils ne reconnaissent pas.
let safariSuffix = "Version/18.2 Safari/605.1.15"

/// Garde une vue web vivante par site : chaque onglet reste connecté et ne se
/// recharge pas quand on change d'onglet.
@MainActor
final class WebViewStore: ObservableObject {
    /// Nombre de messages non lus, lu dans le titre de chaque page, ex. « (3) WhatsApp ».
    @Published var unread: [String: Int] = [:]

    private(set) var views: [String: WKWebView] = [:]
    private var delegates: [String: WebDelegate] = [:]
    private var observers: [NSKeyValueObservation] = []
    private var lastViewed: [String: Date] = [:]
    private var timers: [Timer] = []
    var currentId: String?

    init() {
        // Toutes les 10 minutes : rafraîchit les onglets non consultés pour garder les sessions ouvertes.
        timers.append(Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.keepAlive() }
        })
        // Toutes les 5 minutes : rend durables les cookies de session (connexion gardée après redémarrage).
        timers.append(Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            Task { @MainActor in WebViewStore.persistSessionCookies() }
        })
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { _ in
            Task { @MainActor in WebViewStore.persistSessionCookies() }
        }
    }

    func existing(_ id: String) -> WKWebView? { views[id] }

    func webView(for site: Site) -> WKWebView {
        if let existing = views[site.id] { return existing }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()   // stockage persistant (cookies, connexions)
        config.applicationNameForUserAgent = safariSuffix
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.preferences.isElementFullscreenEnabled = true
        config.suppressesIncrementalRendering = false

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isHidden = true

        let delegate = WebDelegate()
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        delegates[site.id] = delegate

        let id = site.id
        observers.append(webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            let count = WebViewStore.unreadCount(in: wv.title ?? "")
            Task { @MainActor in
                if self?.unread[id] != count { self?.unread[id] = count }
            }
        })

        if let url = URL(string: site.url) {
            webView.load(URLRequest(url: url))
        }
        views[site.id] = webView
        return webView
    }

    func markViewed(_ id: String) {
        currentId = id
        lastViewed[id] = Date()
    }

    private func keepAlive() {
        let now = Date()
        for (id, view) in views where id != currentId && id != "whatsapp" {
            let last = lastViewed[id] ?? .distantPast
            guard now.timeIntervalSince(last) > 600, !view.isLoading, view.url != nil else { continue }
            view.reload()
        }
    }

    nonisolated static func unreadCount(in title: String) -> Int {
        guard let open = title.firstIndex(of: "(") ,
              let close = title[open...].firstIndex(of: ")") else { return 0 }
        return Int(title[title.index(after: open)..<close]) ?? 0
    }

    static func persistSessionCookies() {
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            for cookie in cookies where cookie.isSessionOnly {
                var props = cookie.properties ?? [:]
                props[.expires] = Date().addingTimeInterval(30 * 24 * 3600)
                props.removeValue(forKey: .discard)
                if let durable = HTTPCookie(properties: props) {
                    store.setCookie(durable)
                }
            }
        }
    }
}

/// Conteneur AppKit qui affiche l'onglet actif : changer d'onglet ne fait que
/// montrer/masquer des vues déjà chargées, sans rien recréer.
struct WebHost: NSViewRepresentable {
    let store: WebViewStore
    let currentId: String?

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        return v
    }

    func updateNSView(_ container: NSView, context: Context) {
        for (id, webView) in store.views {
            if webView.superview !== container {
                webView.translatesAutoresizingMaskIntoConstraints = true
                webView.frame = container.bounds
                webView.autoresizingMask = [.width, .height]
                container.addSubview(webView)
            }
            webView.isHidden = (id != currentId)
        }
    }
}

/// Gère les fenêtres pop-up (connexions Google/Apple, paiements), les alertes,
/// l'envoi de fichiers et les téléchargements.
@MainActor
final class WebDelegate: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private var popupWindows: [NSWindow] = []

    // MARK: Pop-ups

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        let popup = WKWebView(frame: NSRect(x: 0, y: 0, width: 700, height: 750), configuration: configuration)
        popup.navigationDelegate = self
        popup.uiDelegate = self

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 750),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = popup
        window.title = "Mes Locations"
        window.center()
        window.makeKeyAndOrderFront(nil)
        popupWindows.append(window)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let window = popupWindows.first(where: { $0.contentView === webView }) {
            window.close()
            popupWindows.removeAll { $0 === window }
        }
    }

    // MARK: Alertes JavaScript

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Annuler")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Annuler")
        completionHandler(alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil)
    }

    // MARK: Envoi de fichiers (photos, documents)

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        completionHandler(panel.runModal() == .OK ? panel.urls : nil)
    }

    // MARK: Téléchargements (factures, relevés)

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download, preferences)
        } else {
            decisionHandler(.allow, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.canShowMIMEType {
            decisionHandler(.allow)
        } else {
            decisionHandler(.download)
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        var destination = folder.appendingPathComponent(suggestedFilename)
        var n = 1
        let base = destination.deletingPathExtension().lastPathComponent
        let ext = destination.pathExtension
        while FileManager.default.fileExists(atPath: destination.path) {
            let name = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            destination = folder.appendingPathComponent(name)
            n += 1
        }
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        NSSound(named: "Glass")?.play()
    }
}

/// Barre de navigation de l'onglet actif.
struct WebToolbar: View {
    let site: Site
    let webView: WKWebView?
    var onBack: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let onBack {
                Button(action: onBack) { Label("Comptabilité", systemImage: "chevron.left.circle.fill") }
                    .help("Revenir à la Comptabilité")
                Divider().frame(height: 16)
            }
            Button { webView?.goBack() } label: { Image(systemName: "chevron.left") }
                .help("Page précédente")
            Button { webView?.goForward() } label: { Image(systemName: "chevron.right") }
                .help("Page suivante")
            Button { webView?.reload() } label: { Image(systemName: "arrow.clockwise") }
                .help("Recharger")
            Button {
                if let url = URL(string: site.url) { webView?.load(URLRequest(url: url)) }
            } label: { Image(systemName: "house") }
                .help("Revenir à la page d'accueil du site")
            SiteIcon(site: site, size: 18)
            Text(site.name).font(.headline)
            Spacer()
            Button {
                if let url = webView?.url { NSWorkspace.shared.open(url) }
            } label: { Image(systemName: "safari") }
                .help("Ouvrir cette page dans Safari")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
