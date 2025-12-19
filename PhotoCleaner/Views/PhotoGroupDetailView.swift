import SwiftUI
import Photos

struct OnboardingView: View {
    @ObservedObject var photoService: PhotoLibraryService
    
    var body: some View {
        VStack(spacing: 30) {
            Spacer()
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 80))
                .foregroundColor(.blue)
            
            VStack(spacing: 12) {
                Text("사진 접근 권한이 필요해요")
                    .font(.title2.bold())
                Text("비슷한 사진을 묶어서 보여드리기 위해\n사진첩 접근 권한이 꼭 필요합니다.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
            }
            
            Button(action: { photoService.requestPermission() }) {
                Text("권한 허용하기")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
            }
            .padding(.horizontal, 40)
            
            Spacer()
        }
        .padding()
    }
}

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
                Text("\(selection.count)장의 사진이 선택됨")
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
                message: Text("선택한 \(selection.count)장의 사진을 정말 삭제할까요?"),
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

struct SelectablePhotoCard: View {
    let asset: PHAsset
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                ThumbnailView(asset: asset, size: CGSize(width: 200, height: 200))
                    .cornerRadius(12)
                
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundColor(isSelected ? .blue : .white)
                    .padding(8)
                    .shadow(radius: 2)
            }
        }
        .buttonStyle(.plain)
    }
}
