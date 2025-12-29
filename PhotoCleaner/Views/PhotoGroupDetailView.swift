import SwiftUI
import Photos

struct PhotoGroupDetailView: View {
    let group: PhotoGroup
    @ObservedObject var photoService: PhotoLibraryService
    @State private var selection: Set<String> = []
    @Environment(\.presentationMode) var presentationMode
    @State private var showingDeleteAlert = false
    
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 10) {
                    ForEach(group.assets, id: \.localIdentifier) { asset in
                        SelectablePhotoCard(asset: asset, isSelected: selection.contains(asset.localIdentifier)) {
                            if selection.contains(asset.localIdentifier) {
                                selection.remove(asset.localIdentifier)
                            } else {
                                selection.insert(asset.localIdentifier)
                            }
                        }
                    }
                }
                .padding()
            }
            
            // Bottom Action Bar
            VStack {
                Text(String(format: NSLocalizedString("%lld장의 사진이 선택됨", comment: ""), selection.count))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                
                HStack(spacing: 15) {
                    Button(action: {
                        if selection.count == group.assets.count {
                            selection.removeAll()
                        } else {
                            selection = Set(group.assets.map { $0.localIdentifier })
                        }
                    }) {
                        Text(selection.count == group.assets.count ? "선택 해제" : "전체 선택")
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color(uiColor: .secondarySystemBackground))
                            .cornerRadius(12)
                    }
                    
                    Button(action: { showingDeleteAlert = true }) {
                        Text("삭제하기")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(selection.isEmpty ? Color.gray : Color.red)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                    .disabled(selection.isEmpty)
                }
                .padding()
            }
            .background(.ultraThinMaterial)
        }
        .navigationTitle("상세 보기")
        .alert(isPresented: $showingDeleteAlert) {
            Alert(
                title: Text("사진 삭제 확인"),
                message: Text(String(format: NSLocalizedString("선택한 %lld장의 사진을 정말 삭제할까요?", comment: ""), selection.count)),
                primaryButton: .destructive(Text("삭제")) {
                    deleteSelected()
                },
                secondaryButton: .cancel(Text("취소"))
            )
        }
    }
    
    private func deleteSelected() {
        let assetsToDelete = group.assets.filter { selection.contains($0.localIdentifier) }
        photoService.deleteAssets(assetsToDelete) { success in
            if success {
                presentationMode.wrappedValue.dismiss()
            }
        }
    }
}
