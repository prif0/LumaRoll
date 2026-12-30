import UIKit
import SwiftUI

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = (try? PhotoShareJob.providers(in: items)) ?? []
        let group = ShareProfiles.group
        // Only offer direct delivery after the main app has written a profile list
        // into this exact container. A sideloader may remap either entitlement.
        let connected = group.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("ShareProfiles.json").path) } ?? false
        let sheet = PhotoShareSheet(providers: providers, profiles: ShareProfiles.read(from: group),
            inbox: connected ? group?.appendingPathComponent("Incoming", isDirectory: true) : nil) { [weak self] success in
                if success {
                    self?.extensionContext?.completeRequest(returningItems: nil)
                } else {
                    self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
                }
            }
        let host = UIHostingController(rootView: sheet)
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
    }
}
