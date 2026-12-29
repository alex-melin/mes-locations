import Foundation
import AppKit

/// Mises à jour automatiques : l'app regarde sur GitHub si une version plus récente
/// existe, la télécharge, remplace l'ancienne et redémarre.
@MainActor
final class Updater {
    static let shared = Updater()

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    /// « compte/dépôt » GitHub, inscrit dans l'app au moment de la compilation.
    private var repo: String? {
        let r = (Bundle.main.infoDictionary?["MLUpdateRepo"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        return r.isEmpty ? nil : r
    }

    private var busy = false

    func checkAtLaunch() async {
        try? await Task.sleep(nanoseconds: 5_000_000_000)   // laisse l'app démarrer
        await check(userInitiated: false)
    }

    func check(userInitiated: Bool) async {
        guard !busy else { return }
        guard let repo, let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            if userInitiated { alert("Mises à jour automatiques non configurées", "Cette copie a été compilée sur votre Mac. Installez la version .dmg pour recevoir les mises à jour.") }
            return
        }
        busy = true
        defer { busy = false }

        do {
            var req = URLRequest(url: api)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else { throw URLError(.badServerResponse) }
            let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            guard Self.isNewer(latest, than: Self.currentVersion) else {
                if userInitiated { alert("Mes Locations est à jour", "Vous avez la dernière version (\(Self.currentVersion)).") }
                return
            }
            let assets = json["assets"] as? [[String: Any]] ?? []
            guard let zip = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".zip") == true }),
                  let link = zip["browser_download_url"] as? String,
                  let url = URL(string: link) else { return }

            let notes = (json["body"] as? String ?? "").prefix(600)
            let a = NSAlert()
            a.messageText = "Nouvelle version \(latest) disponible"
            a.informativeText = notes.isEmpty ? "Installer maintenant ? L'app redémarrera toute seule." :
                "\(notes)\n\nInstaller maintenant ? L'app redémarrera toute seule."
            a.addButton(withTitle: "Installer et redémarrer")
            a.addButton(withTitle: "Plus tard")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            try await install(from: url)
        } catch {
            if userInitiated { alert("Impossible de vérifier les mises à jour", error.localizedDescription) }
        }
    }

    private func install(from url: URL) async throws {
        let (tmpZip, _) = try await URLSession.shared.download(from: url)
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("MesLocationsUpdate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let zipPath = work.appendingPathComponent("update.zip")
        try FileManager.default.moveItem(at: tmpZip, to: zipPath)

        try run("/usr/bin/ditto", ["-x", "-k", zipPath.path, work.path])
        guard let newApp = try FileManager.default.contentsOfDirectory(atPath: work.path)
                .first(where: { $0.hasSuffix(".app") }) else { throw URLError(.cannotDecodeContentData) }

        let dest = Bundle.main.bundleURL.path
        let source = work.appendingPathComponent(newApp).path
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done
        rm -rf "\(dest)"
        /usr/bin/ditto "\(source)" "\(dest)"
        /usr/bin/xattr -dr com.apple.quarantine "\(dest)" 2>/dev/null
        open "\(dest)"
        rm -rf "\(work.path)"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", script]
        try p.run()
        // Différé hors de cette tâche : la fermeture attend l'enregistrement des connexions,
        // qui a besoin de la file principale.
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw URLError(.cannotDecodeContentData) }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
