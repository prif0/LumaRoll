import UIKit
import UniformTypeIdentifiers
import ImageIO

final class ShareViewController: UIViewController {
    private let preview = UIImageView()
    private let status = UILabel()
    private let action = UIButton(type: .system)
    private let fm = FileManager.default
    private var file: URL?
    private var type: UTType?
    private var inbox: URL? {
        fm.containerURL(forSecurityApplicationGroupIdentifier:"group.app.prif0.lumaroll")?.appendingPathComponent("Incoming",isDirectory:true)
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white:0.075,alpha:1)
        view.tintColor = UIColor(red:1,green:0.8,blue:0.45,alpha:1)
        let title = UILabel()
        title.text = "LumaRoll"
        title.font = .italicSystemFont(ofSize:28)
        title.textColor = view.tintColor
        let cancel = UIButton(type:.system)
        cancel.setTitle("Cancel",for:.normal)
        cancel.addTarget(self,action:#selector(close),for:.touchUpInside)
        let header = UIStackView(arrangedSubviews:[title,UIView(),cancel])
        preview.contentMode = .scaleAspectFit
        preview.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        status.numberOfLines = 0
        status.textAlignment = .center
        status.textColor = .white
        status.text = "Preparing photo…"
        action.configuration = .filled()
        action.isHidden = true
        action.addTarget(self,action:#selector(save),for:.touchUpInside)
        let stack = UIStackView(arrangedSubviews:[header,preview,status,action])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo:g.topAnchor,constant:16),
            stack.bottomAnchor.constraint(equalTo:g.bottomAnchor,constant:-20),
            stack.leadingAnchor.constraint(equalTo:g.leadingAnchor,constant:24),
            stack.trailingAnchor.constraint(equalTo:g.trailingAnchor,constant:-24)])
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        guard let p = providers.first(where:{$0.hasItemConformingToTypeIdentifier("public.image")}) else {
            status.text = "Share one still photo."; return
        }
        let id = p.registeredTypeIdentifiers.first { UTType($0)?.conforms(to:.image) == true } ?? "public.image"
        p.loadFileRepresentation(forTypeIdentifier:id) { [weak self] url,_ in
            guard let url, let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 160*1024*1024,
                let src = CGImageSourceCreateWithURL(url as CFURL,nil), let uti = CGImageSourceGetType(src),
                let type = UTType(uti as String), let ext = type.preferredFilenameExtension,
                let thumb = CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:480] as CFDictionary)
            else { DispatchQueue.main.async { self?.status.text = "Couldn’t load this photo. Try importing it inside LumaRoll." }; return }
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
            do { try FileManager.default.copyItem(at:url,to:tmp) }
            catch { DispatchQueue.main.async { self?.status.text = "Couldn’t save a temporary copy." }; return }
            DispatchQueue.main.async {
                guard let self, self.extensionContext != nil else { try? FileManager.default.removeItem(at:tmp); return }
                self.file = tmp
                self.type = type
                self.preview.image = UIImage(cgImage:thumb)
                let shared = self.inbox != nil
                if !shared && size > 20*1024*1024 { self.status.text = "Too large to copy. Use Open File in Shortcuts."; return }
                self.status.text = shared ? "Open LumaRoll after adding to edit this photo." : "Copy, then open LumaRoll → Photos & Shortcuts → Paste within five minutes."
                self.action.setTitle(shared ? "Add to LumaRoll" : "Copy photo",for:.normal)
                self.action.isHidden = false
            }
        }
    }
    @objc private func save() {
        guard let file, let type else { return }
        do {
            if let inbox {
                try fm.createDirectory(at:inbox,withIntermediateDirectories:true)
                let stage = inbox.appendingPathComponent("." + file.lastPathComponent)
                defer { try? fm.removeItem(at:stage) }
                try fm.copyItem(at:file,to:stage)
                try fm.moveItem(at:stage,to:inbox.appendingPathComponent(file.lastPathComponent))
            } else {
                let data = try Data(contentsOf:file,options:.mappedIfSafe)
                UIPasteboard.general.setItems([[type.identifier:data]],options:[.localOnly:true,.expirationDate:Date(timeIntervalSinceNow:300)])
            }
            close()
        } catch { status.text = "Couldn’t add the photo. Try Open File in Shortcuts." }
    }
    @objc private func close() {
        if let file { try? fm.removeItem(at:file) }
        extensionContext?.completeRequest(returningItems:nil)
    }
}
