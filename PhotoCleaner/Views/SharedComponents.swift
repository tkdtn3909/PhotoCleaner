import SwiftUI
import Photos



struct ThumbnailView: View {
    let asset: PHAsset
    @Environment(\.displayScale) var displayScale
    @State private var image: UIImage? = nil
    @State private var requestID: PHImageRequestID? = nil
    
    var body: some View {
        // Base placeholder that defines the stable size
        Rectangle()
            .fill(Color.gray.opacity(0.1))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
            .clipped()
            .onAppear {
                loadImage()
            }
            .onDisappear {
                cancelLoad()
            }
    }
    
    private func cancelLoad() {
        if let id = requestID {
            PHImageManager.default().cancelImageRequest(id)
            requestID = nil
        }
    }
    
    private func loadImage() {
        cancelLoad() // Cancel any existing request
        
        let manager = PHImageManager.default()
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        
        // Use a standardized size for grid thumbnails to avoid GeometryReader dependency
        // 150pt x scale is usually enough for a 3-column grid
        let approximateWidth: CGFloat = 150
        let targetSize = CGSize(width: approximateWidth * displayScale, height: approximateWidth * displayScale)
        
        self.requestID = manager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { result, _ in
            if let result = result {
                self.image = result
            }
        }
    }
}

struct SelectablePhotoCard: View {
    let asset: PHAsset
    let isSelected: Bool
    var isEditMode: Bool = true 
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                ThumbnailView(asset: asset)
                    .aspectRatio(1, contentMode: .fill)
                
                if isEditMode {
                    ZStack {
                        Circle()
                            .fill(isSelected ? Color.blue : Color.black.opacity(0.3))
                            .frame(width: 24, height: 24)
                            .overlay(
                                Circle()
                                    .stroke(Color.white, lineWidth: 1.5)
                            )
                        
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                    .padding(6)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
