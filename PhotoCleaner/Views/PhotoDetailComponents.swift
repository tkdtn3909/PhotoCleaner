import SwiftUI
import Photos

struct ThumbnailStripView: View {
    let allAssets: [PHAsset]
    @Binding var currentID: String
    let proxy: ScrollViewProxy
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 4) {
                ForEach(allAssets, id: \.localIdentifier) { asset in
                    ThumbnailView(asset: asset)
                        .frame(width: 50, height: 50)
                        .overlay(
                            Rectangle()
                                .stroke(currentID == asset.localIdentifier ? Color.white : Color.clear, lineWidth: 2)
                        )
                        .onTapGesture {
                            currentID = asset.localIdentifier
                            withAnimation {
                                proxy.scrollTo(asset.localIdentifier, anchor: .center)
                            }
                        }
                        .id(asset.localIdentifier)
                }
            }
            .padding(.horizontal)
            .frame(height: 60)
        }
        .frame(height: 70)
        .background(Color.black.opacity(0.8))
        .onAppear {
            proxy.scrollTo(currentID, anchor: .center)
        }
        .id(currentID)
    }
}

struct DetailImage: View {
    let asset: PHAsset
    let targetSize: CGSize
    @State private var image: UIImage? = nil
    @State private var isLoading = true
    @Environment(\.displayScale) var displayScale
    
    var body: some View {
        ZStack {
            Color.black
            Color.white.opacity(0.05)
            
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.5)
            }
        }
        .onAppear {
            loadImage(size: targetSize)
        }
        .id(asset.localIdentifier)
    }
    
    private func loadImage(asset: PHAsset? = nil, size: CGSize) {
        let targetAsset = asset ?? self.asset
        let manager = PHImageManager.default()
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        
        let scale = displayScale
        let requestWidth = size.width > 10 ? size.width : 1024
        let requestHeight = size.height > 10 ? size.height : 1024
        
        let finalSize = CGSize(
            width: requestWidth * scale,
            height: requestHeight * scale
        )
        
        manager.requestImage(for: targetAsset, targetSize: finalSize, contentMode: .aspectFit, options: options) { result, info in
            DispatchQueue.main.async {
                if let result = result {
                    self.image = result
                    self.isLoading = false
                }
            }
        }
    }
}
