import RedactRender
import SwiftUI
import UniformTypeIdentifiers

final class ShareController: UIViewController {
    private let editor = Editor()
    private let prefs = Preferences()
    override func viewDidLoad() {
        super.viewDidLoad()
        editor.busy = true
        let root = MobileEditor(editor: editor, prefs: prefs) { [weak self] in
            self?.editor.reset()
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        guard let provider = items.flatMap({ $0.attachments ?? [] }).first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) else {
            editor.busy = false
            editor.error = "分享内容不含图片。"
            return
        }
        provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] url, _ in
            let result = Result<Data, Error> {
                guard let url else { throw ImageError.input }
                return try Data(contentsOf: url, options: .alwaysMapped)
            }
            Task { @MainActor in
                guard let self else { return }
                do {
                    guard self.prefs.error == nil else { throw ImageError.input }
                    try self.editor.load(result.get(), rules: self.prefs.rules, compact: true, mode: self.prefs.mode)
                } catch {
                    self.editor.busy = false
                    self.editor.error = self.prefs.error ?? error.localizedDescription
                }
            }
        }
    }
}
