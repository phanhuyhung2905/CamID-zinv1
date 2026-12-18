import Foundation
import LocalAuthentication
import UIKit

struct VaultPhotoItem: Identifiable, Hashable {
    let id: String
    let fileURL: URL
    let createdAt: Date
}

@MainActor
final class PrivateVaultService: ObservableObject {
    @Published private(set) var isUnlocked: Bool = false
    @Published private(set) var items: [VaultPhotoItem] = []
    @Published var authErrorMessage: String? = nil

    private var vaultDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("CamIDPrivateVault", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var resValues = URLResourceValues()
            resValues.isExcludedFromBackup = true
            var mutableDir = dir
            try? mutableDir.setResourceValues(resValues)
        }
        return dir
    }

    func authenticateAndUnlock() {
        let context = LAContext()
        context.localizedFallbackTitle = "Dùng mật mã iPhone"
        var error: NSError?
        let reason = "Mở khóa Kho Ảnh Riêng Tư CamID"

        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, evalError in
                Task { @MainActor [weak self] in
                    if success {
                        self?.isUnlocked = true
                        self?.authErrorMessage = nil
                        self?.reloadItems()
                    } else {
                        self?.authErrorMessage = evalError?.localizedDescription ?? "Xác thực không thành công."
                    }
                }
            }
        } else {
            // Device has no passcode configured; unlock directly with notice
            isUnlocked = true
            authErrorMessage = nil
            reloadItems()
        }
    }

    func lock() {
        isUnlocked = false
    }

    func reloadItems() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: vaultDirectory, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles]) else {
            items = []
            return
        }
        items = urls
            .filter { ["jpg", "jpeg", "png", "heic"].contains($0.pathExtension.lowercased()) }
            .map { url in
                let attrs = try? fm.attributesOfItem(atPath: url.path)
                let date = (attrs?[.creationDate] as? Date) ?? Date()
                return VaultPhotoItem(id: url.lastPathComponent, fileURL: url, createdAt: date)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func importPhotoData(_ data: Data) {
        let fileName = "vault_\(UUID().uuidString.prefix(8)).jpg"
        let dest = vaultDirectory.appendingPathComponent(fileName)
        try? data.write(to: dest, options: .atomic)
        reloadItems()
    }

    func deleteItem(_ item: VaultPhotoItem) {
        try? FileManager.default.removeItem(at: item.fileURL)
        reloadItems()
    }

    func loadData(for item: VaultPhotoItem) -> Data? {
        try? Data(contentsOf: item.fileURL)
    }
}
