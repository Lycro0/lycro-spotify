import UIKit
import UniformTypeIdentifiers

/// Native document picker (asCopy) – more reliable than SwiftUI's fileImporter, especially inside sheets.
final class DocPicker: NSObject, UIDocumentPickerDelegate {
    static let shared = DocPicker()
    private var onPick: (@MainActor ([URL]) -> Void)?
    var onLog: (@MainActor (String) -> Void)?

    @MainActor func present(_ cb: @escaping @MainActor ([URL]) -> Void) {
        onPick = cb
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.zip, .json, .data], asCopy: true)
        p.allowsMultipleSelection = true
        p.delegate = self
        var top = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.rootViewController
        while let next = top?.presentedViewController { top = next }
        guard let vc = top else { onLog?("Could not find a screen to show the file picker from."); return }
        onLog?("Opening file picker…")
        vc.present(p, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let cb = onPick, lg = onLog
        let names = urls.map { $0.lastPathComponent }.joined(separator: ", ")
        Task { @MainActor in lg?("Picker returned \(urls.count) file(s): \(names)"); cb?(urls) }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let lg = onLog
        Task { @MainActor in lg?("Picker closed without a file.") }
    }
}
