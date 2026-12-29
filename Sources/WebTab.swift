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
    private var homes: [String: URL] = [:]
    private var lastViewed: [String: Date] = [:]
    private var nextRefresh: [String: Date] = [:]
    private var timers: [Timer] = []
    private var activity: NSObjectProtocol?
    var currentId: String?
    /// Indique si un site doit rester connecté (Réglages › Sites).
    var shouldKeepConnected: (String) -> Bool = { _ in true }

    init() {
        // Empêche macOS d'endormir l'app en arrière-plan, ce qui arrêterait les minuteries.
        // Le Mac peut toujours se mettre en veille.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Garder les sites connectés")
        // Toutes les minutes : signale une présence, et rafraîchit les sites dont c'est le tour.
        timers.append(Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.keepAlive() }
        })
        // Toutes les 5 minutes : rend durables les cookies de session (connexion gardée après redémarrage).
        // AppDelegate le refait à la fermeture.
        timers.append(Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            Task { @MainActor in WebViewStore.persistSessionCookies() }
        })
        // Au réveil du Mac : rafraîchit tout, une fois le Wi-Fi revenu.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                self?.nextRefresh.removeAll()
                self?.keepAlive()
            }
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
        if #available(macOS 14.0, *) {
            config.preferences.inactiveSchedulingPolicy = .none   // ne pas suspendre les onglets masqués
        }
        config.userContentController.addUserScript(
            WKUserScript(source: KeepAliveScript.trackDrafts, injectionTime: .atDocumentStart,
                         forMainFrameOnly: true, in: KeepAliveScript.world))

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isHidden = true

        let delegate = WebDelegate()
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        delegate.tab = webView
        delegates[site.id] = delegate

        let id = site.id
        observers.append(webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            let count = WebViewStore.unreadCount(in: wv.title ?? "")
            Task { @MainActor in
                if self?.unread[id] != count { self?.unread[id] = count }
            }
        })

        if let url = URL(string: site.url) {
            homes[site.id] = url
            webView.load(URLRequest(url: url))
        }
        nextRefresh[site.id] = Date().addingTimeInterval(.random(in: 480...600))
        views[site.id] = webView
        return webView
    }

    func markViewed(_ id: String) {
        // L'onglet quitté vient d'être consulté, lui aussi.
        if let currentId { lastViewed[currentId] = Date() }
        currentId = id
        lastViewed[id] = Date()
    }

    private func keepAlive() {
        let now = Date()
        for (id, view) in views where shouldKeepConnected(id) && !view.isLoading {
            guard let url = view.url else {
                // Page jamais chargée (pas de réseau au lancement) : nouvel essai.
                if let home = homes[id] { view.load(URLRequest(url: home)) }
                continue
            }
            view.evaluateJavaScript(KeepAliveScript.presence, in: nil, in: KeepAliveScript.world)

            // WhatsApp garde sa propre liaison permanente.
            guard id != "whatsapp", now >= nextRefresh[id] ?? .distantPast,
                  !KeepAliveScript.isLogout(url) else { continue }
            nextRefresh[id] = now.addingTimeInterval(.random(in: 480...600))
            refresh(id, view)
        }
    }

    /// Recharge un onglet laissé de côté. S'il est affiché, consulté récemment, ou s'il contient
    /// une saisie, contacte seulement le serveur sans toucher à la page.
    private func refresh(_ id: String, _ view: WKWebView) {
        view.evaluateJavaScript(KeepAliveScript.hasDraft, in: nil, in: KeepAliveScript.world) { [weak self] result in
            guard let self else { return }
            var hasDraft = true   // en cas de doute, ne pas recharger
            if case .success(let value) = result { hasDraft = (value as? Bool) ?? true }
            let idle = Date().timeIntervalSince(self.lastViewed[id] ?? .distantPast) > 600
            let fromForm = self.delegates[id]?.loadedFromForm ?? false
            if id != self.currentId, idle, !hasDraft, !fromForm {
                view.reload()
            } else {
                view.evaluateJavaScript(KeepAliveScript.ping, in: nil, in: KeepAliveScript.world)
            }
        }
    }

    nonisolated static func unreadCount(in title: String) -> Int {
        guard let open = title.firstIndex(of: "(") ,
              let close = title[open...].firstIndex(of: ")") else { return 0 }
        return Int(title[title.index(after: open)..<close]) ?? 0
    }

    static func persistSessionCookies(completion: @escaping () -> Void = {}) {
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            let group = DispatchGroup()
            for cookie in cookies where cookie.isSessionOnly {
                var props = cookie.properties ?? [:]
                props[.expires] = Date().addingTimeInterval(30 * 24 * 3600)
                props.removeValue(forKey: .discard)
                if cookie.isHTTPOnly { props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
                if let durable = HTTPCookie(properties: props) {
                    group.enter()
                    store.setCookie(durable) { group.leave() }
                }
            }
            group.notify(queue: .main) { completion() }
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
    /// Onglet principal (les pop-ups partagent ce délégué).
    weak var tab: WKWebView?
    /// La page affichée vient de l'envoi d'un formulaire : la recharger le renverrait.
    private(set) var loadedFromForm = false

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
            if webView === tab, navigationAction.targetFrame?.isMainFrame == true {
                loadedFromForm = (navigationAction.request.httpMethod ?? "GET") != "GET"
            }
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
