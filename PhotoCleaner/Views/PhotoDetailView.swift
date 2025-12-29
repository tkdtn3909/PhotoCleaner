import SwiftUI
import Photos

struct PhotoDetailView: View {
    @State private var allAssets: [PHAsset]
    let initialAsset: PHAsset
    @ObservedObject var photoService: PhotoLibraryService
    @Environment(\.dismiss) var dismiss
    
    @State private var currentID: String
    @State private var dragOffset: CGSize = .zero
    
    init(allAssets: [PHAsset], initialAsset: PHAsset, photoService: PhotoLibraryService) {
        self._allAssets = State(initialValue: allAssets)
        self.initialAsset = initialAsset
        self.photoService = photoService
        self._currentID = State(initialValue: initialAsset.localIdentifier)
    }
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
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
                        // Manual scroll trigger via custom binding logic would be ideal, 
                        // but let's use a simpler approach: the thumbnailStrip itself 
                        // will handle its own scrolling when currentID changes by being a separate view.
                        .offset(y: dragOffset.height)
                        .opacity(1.0 - Double(abs(dragOffset.height) / 500))
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 5)
                                .onChanged { value in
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
                        ThumbnailStripView(allAssets: allAssets, currentID: $currentID, proxy: proxy)
                        
                        // New Footer Action Bar
                        footerBar
                    }
                }
            }
        }
        .statusBar(hidden: true)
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
        let currentCount = allAssets.count
        
        // Immediate local UI update
        if currentCount <= 1 {
            photoService.archiveAssets([assetToArchive])
            dismiss()
        } else {
            // 1. Calculate next photo
            let nextIndex = index < currentCount - 1 ? index + 1 : index - 1
            let nextID = allAssets[max(0, nextIndex)].localIdentifier
            
            // 2. Perform updates without delay for snappy feel, but with controlled animation
            withAnimation(.easeInOut(duration: 0.25)) {
                currentID = nextID
                _ = allAssets.remove(at: index as Int)
            }
            
            // 3. Perform heavy data work in background
            photoService.archiveAssets([assetToArchive])
        }
    }
    
    private func deleteCurrentAsset() {
        guard let index = allAssets.firstIndex(where: { $0.localIdentifier == currentID }) else { return }
        let assetToDelete = allAssets[index]
        let currentCount = allAssets.count
        
        // Wait for system confirmation.
        photoService.deleteAssets([assetToDelete]) { success in
            if success {
                // UI update on confirmation
                if currentCount <= 1 {
                    dismiss()
                } else {
                    let nextIndex = index < currentCount - 1 ? index + 1 : index - 1
                    let nextID = allAssets[max(0, nextIndex)].localIdentifier
                    
                    withAnimation(.easeInOut(duration: 0.25)) {
                        currentID = nextID
                        _ = allAssets.remove(at: index as Int)
                    }
                }
            }
        }
    }

}

