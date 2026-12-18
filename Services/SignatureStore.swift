import UIKit

/// Persistent storage for user's hand-drawn transparent PNG photographer signature.
final class SignatureStore: ObservableObject {
    static let shared = SignatureStore()

    @Published private(set) var signatureImage: UIImage? = nil

    private var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CamID_Handwritten_Signature.png")
    }

    private init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let img = UIImage(data: data) else {
            signatureImage = nil
            return
        }
        signatureImage = img
    }

    func save(_ image: UIImage) {
        if let png = image.pngData() {
            try? png.write(to: fileURL, options: .atomic)
            DispatchQueue.main.async {
                self.signatureImage = image
            }
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        DispatchQueue.main.async {
            self.signatureImage = nil
        }
    }
}
