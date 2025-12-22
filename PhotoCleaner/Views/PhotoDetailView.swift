import SwiftUI
import Photos

struct PhotoDetailView: View {
    let allAssets: [PHAsset]
    let initialAsset: PHAsset
    @ObservedObject var photoService: PhotoLibraryService
    @Environment(\.dismiss) var dismiss
    
    @State private var currentID: String
    @State private var dragOffset: CGSize = .zero
    
    init(allAssets: [PHAsset], initialAsset: PHAsset, photoService: PhotoLibraryService) {
        self.allAssets = allAssets
        self.initialAsset = initialAsset
        self.photoService = photoService
        self._currentID = State(initialValue: initialAsset.localIdentifier)
    }
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // Top Bar
                    HStack {
                        Button(action: { dismiss() }) {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                Text("뒤로")
                            }
                            .foregroundColor(.blue)
                        }
                        Spacer()
                    }
                    .padding()
                    .background(Color.black.opacity(0.8))
                    
                    // Main Photo Swiper
                    TabView(selection: $currentID) {
                        ForEach(allAssets, id: \.localIdentifier) { asset in
                            DetailImage(asset: asset, targetSize: geometry.size)
                                .tag(asset.localIdentifier)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .offset(y: dragOffset.height)
                    .opacity(1.0 - Double(abs(dragOffset.height) / 500))
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 5)
                            .onChanged { value in
                                // Only track if vertical movement is clearly dominant to avoid jiggling during horizontal paging
                                if abs(value.translation.height) > abs(value.translation.width) + 10 {
                                    if value.translation.height > 0 {
                                        dragOffset = value.translation
                                    }
                                }
                            }
                            .onEnded { value in
                                let velocity = value.predictedEndLocation.y - value.location.y
                                if value.translation.height > 60 || velocity > 250 {
                                    dismiss()
                                } else {
                                    withAnimation(.spring()) {
                                        dragOffset = .zero
                                    }
                                }
                            }
                    )
                    
                    // Bottom Thumbnail Strip
                    thumbnailStrip
                    
                    // New Footer Action Bar
                    footerBar
                }
            }
        }
        .statusBar(hidden: true)
    }
    
    private var thumbnailStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) { // Changed to LazyHStack for performance
                    ForEach(allAssets, id: \.localIdentifier) { asset in
                        ThumbnailView(asset: asset)
                            .frame(width: 50, height: 50) // Slightly smaller for higher density/speed
                            .overlay(
                                Rectangle()
                                    .stroke(currentID == asset.localIdentifier ? Color.white : Color.clear, lineWidth: 2)
                            )
                            .onTapGesture {
                                currentID = asset.localIdentifier
                            }
                            .id(asset.localIdentifier)
                    }
                }
                .padding(.horizontal)
                .frame(height: 60) // Standard height
            }
            .frame(height: 70)
            .background(Color.black.opacity(0.8))
            .onChange(of: currentID) { _, newValue in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
            .onAppear {
                proxy.scrollTo(currentID, anchor: .center)
            }
        }
    }

    private var footerBar: some View {
        HStack {
            // Delete Button
            Button(action: { deleteCurrentAsset() }) {
                Image(systemName: "trash")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.red)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.1))
                    .contentShape(Circle())
                    .clipShape(Circle())
            }
            
            Spacer()
            
            // Archive Button
            Button(action: { archiveCurrentAsset() }) {
                Image(systemName: "archivebox")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.blue)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.1))
                    .contentShape(Circle())
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .background(Color.black.opacity(0.85))
        .ignoresSafeArea(edges: .bottom)
    }

    private func archiveCurrentAsset() {
        guard let index = allAssets.firstIndex(where: { $0.localIdentifier == currentID }) else { return }
        let assetToArchive = allAssets[index]
        
        photoService.archiveAssets([assetToArchive])
        
        // Navigate
        if allAssets.count <= 1 {
            dismiss()
        } else {
            let nextIndex = index < allAssets.count - 1 ? index + 1 : index - 1
            currentID = allAssets[max(0, nextIndex)].localIdentifier
        }
    }
    
    private func deleteCurrentAsset() {
        guard let index = allAssets.firstIndex(where: { $0.localIdentifier == currentID }) else { return }
        let assetToDelete = allAssets[index]
        
        photoService.deleteAssets([assetToDelete]) { success in
            if success {
                if allAssets.count <= 1 {
                    dismiss()
                } else {
                    // Navigate to next or previous photo before the list is updated
                    let nextIndex = index < allAssets.count - 1 ? index + 1 : index - 1
                    currentID = allAssets[max(0, nextIndex)].localIdentifier
                }
            }
        }
    }
}

private struct DetailImage: View {
    let asset: PHAsset
    let targetSize: CGSize
    @State private var image: UIImage? = nil
    @State private var isLoading = true
    @Environment(\.displayScale) var displayScale
    
    var body: some View {
        ZStack {
            Color.black // Base background
            
            // Subtle gray tint so "black screen" is distinguishable from "not loaded"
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
        .onChange(of: asset) { _, nextAsset in
            self.image = nil
            self.isLoading = true
            loadImage(asset: nextAsset, size: targetSize)
        }
    }
    
    private func loadImage(asset: PHAsset? = nil, size: CGSize) {
        let targetAsset = asset ?? self.asset
        let manager = PHImageManager.default()
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        
        // Use the size passed from parent GeometryReader
        let scale = displayScale
        
        // Defensive: if size is practically zero, use a large standard size to ensure image loads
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
                    print("✅ DetailImage loaded for: \(targetAsset.localIdentifier)")
                } else {
                    if let error = info?[PHImageErrorKey] as? Error {
                        print("❌ Error loading detail image for \(targetAsset.localIdentifier): \(error.localizedDescription)")
                    }
                }
            }
        }
    }
}
