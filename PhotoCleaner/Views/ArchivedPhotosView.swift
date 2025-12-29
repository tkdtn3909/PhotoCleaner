import SwiftUI
import Photos

struct ArchivedPhotosView: View {
    @ObservedObject var photoService: PhotoLibraryService
    @State private var archivedAssets: [PHAsset] = []
    @State private var selection: Set<String> = []
    @State private var isEditMode = false
    @State private var showingDeleteAlert = false
    @Environment(\.dismiss) var dismiss
    
    private let columns = [
        GridItem(.adaptive(minimum: 100), spacing: 2)
    ]
    
    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                
                if archivedAssets.isEmpty {
                    emptyView
                } else {
                    mainGridView
                }
                
                if isEditMode && !selection.isEmpty {
                    actionButtons
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("보관된 사진")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !archivedAssets.isEmpty {
                        Button(isEditMode ? "완료" : "선택") {
                            withAnimation {
                                isEditMode.toggle()
                                if !isEditMode { selection.removeAll() }
                            }
                        }
                    }
                }
            }
            .onAppear {
                loadArchivedAssets()
            }
            .alert(isPresented: $showingDeleteAlert) {
                Alert(
                    title: Text("사진 영구 삭제"),
                    message: Text(String(format: NSLocalizedString("선택한 %lld장의 사진을 영구히 삭제하시겠습니까?", comment: ""), selection.count)),
                    primaryButton: .destructive(Text("삭제")) {
                        deleteSelected()
                    },
                    secondaryButton: .cancel(Text("취소"))
                )
            }
        }
    }
    
    private var emptyView: some View {
        VStack(spacing: 20) {
            Image(systemName: "archivebox")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            Text("보관된 사진이 없습니다")
                .font(.headline)
            Text("정리 목록에서 '보관'을 누르면 이곳에 나타납니다.")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }
    
    private var mainGridView: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(archivedAssets, id: \.localIdentifier) { asset in
                    SelectablePhotoCard(
                        asset: asset,
                        isSelected: selection.contains(asset.localIdentifier),
                        isEditMode: isEditMode
                    ) {
                        if isEditMode {
                            handleSelection(for: asset.localIdentifier)
                        }
                    }
                }
            }
            .padding(.bottom, 100)
        }
    }
    
    private var actionButtons: some View {
        HStack(spacing: 20) {
            // Restore Button
            Button(action: { restoreSelected() }) {
                HStack {
                    Image(systemName: "arrow.uturn.backward")
                    Text("복원")
                }
                .fontWeight(.bold)
                .foregroundColor(.white)
                .padding(.vertical, 16)
                .padding(.horizontal, 24)
                .background(Capsule().fill(Color.blue))
            }
            
            // Permanent Delete Button
            Button(action: { showingDeleteAlert = true }) {
                HStack {
                    Image(systemName: "trash.fill")
                    Text("삭제")
                }
                .fontWeight(.bold)
                .foregroundColor(.white)
                .padding(.vertical, 16)
                .padding(.horizontal, 24)
                .background(Capsule().fill(Color.red))
            }
        }
        .padding(.bottom, 30)
    }
    
    private func loadArchivedAssets() {
        let options = PHFetchOptions()
        let ids = Array(photoService.keptAssetIds)
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: options)
        var assets: [PHAsset] = []
        fetchResult.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        self.archivedAssets = assets
    }
    
    private func handleSelection(for id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }
    
    private func restoreSelected() {
        let assetsToRestore = archivedAssets.filter { selection.contains($0.localIdentifier) }
        photoService.unarchiveAssets(assetsToRestore)
        withAnimation {
            selection.removeAll()
            loadArchivedAssets()
        }
    }
    
    private func deleteSelected() {
        let assetsToDelete = archivedAssets.filter { selection.contains($0.localIdentifier) }
        photoService.deleteAssets(assetsToDelete) { success in
            if success {
                withAnimation {
                    selection.removeAll()
                    loadArchivedAssets()
                }
            }
        }
    }
}
