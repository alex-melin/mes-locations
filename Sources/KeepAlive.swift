import AppKit
import WebKit

/// Scripts utilisés pour garder les sessions actives. Ils tournent dans un espace isolé :
/// les sites ne voient pas leurs variables.
enum KeepAliveScript {
    static let world = WKContentWorld.defaultClient

    /// Retient les champs modifiés par l'utilisateur, pour ne jamais recharger une page
    /// qui contient une saisie en cours.
    static let trackDrafts = """
    (() => {
      const edited = new Set();
      document.addEventListener('input', e => {
        if (e.isTrusted) edited.add(e.composedPath()[0] || e.target);
      }, true);
      window.__mlHasDraft = () => {
        for (const el of edited) {
          if (!el.isConnected) { edited.delete(el); continue; }
          const text = el.isContentEditable ? el.textContent : el.value;
          if (text && text.trim() !== '') return true;
        }
        return false;
      };
    })();
    """

    static let hasDraft = "window.__mlHasDraft ? window.__mlHasDraft() : false"

    /// Signale une présence aux minuteries d'inactivité de la page.
    static let presence = """
    (() => {
      for (const type of ['pointermove', 'mousemove']) {
        document.dispatchEvent(new MouseEvent(type, { bubbles: true, clientX: 5, clientY: 5 }));
      }
      return true;
    })()
    """

    /// Redemande la page au serveur, sans toucher à ce qui est affiché.
    static let ping = """
    (() => {
      fetch(location.href, { credentials: 'include', cache: 'no-store' }).catch(() => {});
      return true;
    })()
    """

    /// Pages à ne jamais redemander : elles fermeraient la session.
    static func isLogout(_ url: URL) -> Bool {
        let address = url.absoluteString.lowercased()
        return ["logout", "log-out", "signout", "sign-out", "logoff", "deconnexion", "déconnexion", "d%c3%a9connexion"]
            .contains { address.contains($0) }
    }
}

/// Enregistre les connexions avant de laisser l'app se fermer.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var replied = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        WebViewStore.persistSessionCookies { [weak self] in self?.finishTermination() }
        // Sécurité : ne jamais bloquer la fermeture plus de 3 secondes.
        perform(#selector(finishTermination), with: nil, afterDelay: 3, inModes: [.common, .modalPanel])
        return .terminateLater
    }

    @objc private func finishTermination() {
        guard !replied else { return }
        replied = true
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}
