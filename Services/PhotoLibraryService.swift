import Foundation
import Photos
import UIKit

struct PhotoAlbumSummary: Identifiable, Hashable {
    let id: String
    let title: String
    let count: Int
    let collection: PHAssetCollection
}

@MainActor
final class PhotoLibraryService: ObservableObject {
    @Published private(set) var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var recentAssets: [PHAsset] = []
    @Published private(set) var favoriteAssets: [PHAsset] = []
    @Published private(set) var albums: [PhotoAlbumSummary] = []
    @Published private(set) var lastCapturedThumbnail: UIImage? = nil
    @Published var statusMessage: String? = nil

    private let imageManager = PHCachingImageManager()

    var hasAccess: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    func requestAccessAndLoad() {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        authorizationStatus = current
        if current == .authorized || current == .limited {
            reloadLibrary()
        } else if current == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] newStatus in
                Task { @MainActor in
                    self?.authorizationStatus = newStatus
                    if newStatus == .authorized || newStatus == .limited {
                        self?.reloadLibrary()
                    }
                }
            }
        }
    }

    func reloadLibrary() {
        guard hasAccess else { return }

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        fetchOptions.fetchLimit = 240

        let result = PHAsset.fetchAssets(with: fetchOptions)
        var recents: [PHAsset] = []
        recents.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            recents.append(asset)
        }
        recentAssets = recents

        let favOptions = PHFetchOptions()
        favOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        favOptions.predicate = NSPredicate(format: "mediaType == %d AND favorite == YES", PHAssetMediaType.image.rawValue)
        let favResult = PHAsset.fetchAssets(with: favOptions)
        var favs: [PHAsset] = []
        favResult.enumerateObjects { asset, _, _ in
            favs.append(asset)
        }
        favoriteAssets = favs

        // Load Smart & User Albums
        var albumList: [PhotoAlbumSummary] = []
        let smartAlbums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .any, options: nil)
        smartAlbums.enumerateObjects { collection, _, _ in
            let countOpts = PHFetchOptions()
            countOpts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            let count = PHAsset.fetchAssets(in: collection, options: countOpts).count
            if count > 0, let title = collection.localizedTitle {
                albumList.append(PhotoAlbumSummary(id: collection.localIdentifier, title: title, count: count, collection: collection))
            }
        }
        let userAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        userAlbums.enumerateObjects { collection, _, _ in
            let countOpts = PHFetchOptions()
            countOpts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            let count = PHAsset.fetchAssets(in: collection, options: countOpts).count
            if count > 0, let title = collection.localizedTitle {
                albumList.append(PhotoAlbumSummary(id: collection.localIdentifier, title: title, count: count, collection: collection))
            }
        }
        albums = albumList.sorted { $0.count > $1.count }

        if let first = recents.first {
            loadThumbnail(for: first, targetSize: CGSize(width: 140, height: 140)) { [weak self] img in
                self?.lastCapturedThumbnail = img
            }
        }
    }

    func fetchAssets(in collection: PHAssetCollection) -> [PHAsset] {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let res = PHAsset.fetchAssets(in: collection, options: opts)
        var list: [PHAsset] = []
        res.enumerateObjects { asset, _, _ in
            list.append(asset)
        }
        return list
    }

    func loadThumbnail(for asset: PHAsset, targetSize: CGSize, completion: @escaping (UIImage?) -> Void) {
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .opportunistic
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = true
        imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFill,
            options: opts
        ) { image, _ in
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    /// Loads full-resolution raw Data (preserving original EXIF, TIFF, GPS & Depth info!).
    func loadFullImageData(for asset: PHAsset) async -> Data? {
        await withCheckedContinuation { continuation in
            let opts = PHImageRequestOptions()
            opts.isNetworkAccessAllowed = true
            opts.deliveryMode = .highQualityFormat
            opts.version = .current
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
    }

    /// Saves a brand-new exported image copy to the user's Photos library WITHOUT ever altering the original photo.
    func saveNewPhotoData(_ data: Data) async -> Result<Void, Error> {
        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if current == .notDetermined {
            let granted = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard granted == .authorized || granted == .limited else {
                return .failure(NSError(domain: "CamID", code: 1, userInfo: [NSLocalizedDescriptionKey: "Chưa được cấp quyền lưu ảnh vào Thư viện."]))
            }
        } else if current != .authorized && current != .limited {
            return .failure(NSError(domain: "CamID", code: 2, userInfo: [NSLocalizedDescriptionKey: "Vui lòng bật quyền Thư viện Ảnh trong Cài đặt iPhone."]))
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: data, options: nil)
            }
            if hasAccess {
                reloadLibrary()
            }
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    func toggleFavorite(for asset: PHAsset) async {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetChangeRequest(for: asset)
                req.isFavorite = !asset.isFavorite
            }
            reloadLibrary()
        } catch {
            statusMessage = "Không thể cập nhật yêu thích: \(error.localizedDescription)"
        }
    }

    func deleteAsset(_ asset: PHAsset) async -> Bool {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets([asset] as NSFastEnumeration)
            }
            reloadLibrary()
            return true
        } catch {
            statusMessage = "Không thể xóa ảnh: \(error.localizedDescription)"
            return false
        }
    }
}
