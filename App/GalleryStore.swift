import SwiftUI
import Photos

@MainActor final class GalleryStore: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published var assets: [PHAsset] = []
    @Published var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var error: String?
    private var observing = false
    override init() { super.init(); reload() }
    deinit { if observing { PHPhotoLibrary.shared().unregisterChangeObserver(self) } }
    func connect() async {
        authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        reload()
    }
    func reload() {
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard authorization == .authorized || authorization == .limited else { assets = []; return }
        if !observing { PHPhotoLibrary.shared().register(self); observing = true }
        let options = PHFetchOptions(); options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var images: [PHAsset] = []; result.enumerateObjects { image, _, _ in images.append(image) }; assets = images
    }
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) { Task { @MainActor in self.reload() } }
    static func data(for asset: PHAsset) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions(); options.isNetworkAccessAllowed = true; options.version = .current; options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
                if let error = info?[PHImageErrorKey] as? Error { continuation.resume(throwing: error) }
                else if let data { continuation.resume(returning: data) }
                else { continuation.resume(throwing: EditorFailure.invalidImage) }
            }
        }
    }
    static func saveCopy(_ data: Data) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw EditorFailure.permission }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions(); options.uniformTypeIdentifier = "public.jpeg"
            request.addResource(with: .photo, data: data, options: options)
        }
    }
}
struct PhotoTile: View {
    let asset: PHAsset
    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID?
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.white.opacity(0.06)
                if let image { Image(uiImage: image).resizable().scaledToFill().frame(width: proxy.size.width, height: proxy.size.height).clipped() }
                else { Image(systemName: "photo").foregroundStyle(.secondary) }
            }
        }.aspectRatio(1, contentMode: .fit)
            .task(id: asset.localIdentifier) {
                let options = PHImageRequestOptions(); options.deliveryMode = .highQualityFormat; options.resizeMode = .fast; options.isNetworkAccessAllowed = true
                if let requestID { PHImageManager.default().cancelImageRequest(requestID) }
                requestID = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 320, height: 320), contentMode: .aspectFill, options: options) { value, _ in
                    Task { @MainActor in image = value }
                }
            }
            .onDisappear { if let requestID { PHImageManager.default().cancelImageRequest(requestID); self.requestID = nil } }
    }
}
