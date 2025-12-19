import SwiftUI
import Photos

struct HomeView: View {
    @StateObject private var photoService = PhotoLibraryService()
    
    var body: some View {
        NavigationView {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                
                if photoService.permissionStatus == .authorized || photoService.permissionStatus == .limited {
                    if photoService.isLoading {
                        VStack(spacing: 20) {
                            ZStack {
                                Circle()
                                    .stroke(Color.secondary.opacity(0.2), lineWidth: 8)
                                    .frame(width: 100, height: 100)
                                
                                Circle()
                                    .trim(from: 0, to: photoService.analysisProgress)
                                    .stroke(Color.blue, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                                    .frame(width: 100, height: 100)
                                    .rotationEffect(.degrees(-90))
                                    .animation(.linear, value: photoService.analysisProgress)
                                
                                Text("\(Int(photoService.analysisProgress * 100))%")
                                    .font(.headline)
                            }
                            
                            VStack(spacing: 8) {
                                Text("비슷한 사진을 분석 중입니다...")
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                                
                                Text("\(photoService.currentAnalysisIndex) / \(photoService.totalAnalysisCount)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    } else if photoService.photoGroups.isEmpty {
                        VStack(spacing: 20) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 60))
                                .foregroundColor(.secondary)
                            Text("정리할 비슷한 사진이 없어요")
                                .font(.headline)
                            Button("다시 불러오기") {
                                Task {
                                    await photoService.fetchAndGroupPhotos()
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        List {
                            Section(header: Text("\(photoService.photoGroups.count)개의 묶음 발견")) {
                                ForEach(photoService.photoGroups) { group in
                                    NavigationLink(destination: PhotoGroupDetailView(group: group, photoService: photoService)) {
                                        GroupRow(group: group)
                                    }
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                    }
                } else {
                    OnboardingView(photoService: photoService)
                }
            }
            .navigationTitle("사진 정리")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        Task {
                            await photoService.fetchAndGroupPhotos()
                        }
                    }) {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }
}

struct GroupRow: View {
    let group: PhotoGroup
    
    var body: some View {
        HStack(spacing: 15) {
            if let asset = group.representativeAsset {
                ThumbnailView(asset: asset, size: CGSize(width: 80, height: 80))
                    .cornerRadius(8)
                    .frame(width: 80, height: 80)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(group.dateRangeString)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Text("\(group.assets.count)장의 사진")
                    .font(.headline)
            }
            
            Spacer()
        }
        .padding(.vertical, 4)
    }
}

struct ThumbnailView: View {
    let asset: PHAsset
    let size: CGSize
    @State private var image: UIImage? = nil
    
    var body: some View {
        ZStack {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.2))
                    .frame(width: size.width, height: size.height)
                    .onAppear {
                        loadImage()
                    }
            }
        }
    }
    
    private func loadImage() {
        let manager = PHImageManager.default()
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        
        manager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { result, _ in
            if let result = result {
                self.image = result
            }
        }
    }
}
