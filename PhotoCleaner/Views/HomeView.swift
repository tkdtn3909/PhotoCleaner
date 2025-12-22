import SwiftUI
import Photos

struct PhotoDetailItem: Identifiable {
    var id: String { initialAsset.localIdentifier }
    let initialAsset: PHAsset
    let allAssets: [PHAsset]
}

struct HomeView: View {
    @StateObject private var photoService = PhotoLibraryService()
    @State private var isEditMode = false
    @State private var selection: Set<String> = []
    @State private var showingArchiveSheet = false
    
    // Grid configuration removed in favor of manual row chunking
    
    @State private var detailItem: PhotoDetailItem? = nil
    
    var body: some View {
        NavigationView {
            Group {
                if photoService.permissionStatus == .authorized || photoService.permissionStatus == .limited {
                    if photoService.isLoading && photoService.photoGroups.isEmpty {
                        loadingView
                    } else if photoService.photoGroups.isEmpty {
                        emptyView
                    } else {
                        mainGridView
                    }
                } else {
                    OnboardingView(photoService: photoService)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .safeAreaInset(edge: .top) {
                mainHeader
            }
            .overlay(alignment: .bottom) {
                if isEditMode && !selection.isEmpty {
                    actionButtons
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("")
            .navigationBarHidden(true)
            .fullScreenCover(item: $detailItem) { item in
                PhotoDetailView(allAssets: item.allAssets, initialAsset: item.initialAsset, photoService: photoService)
            }
            .sheet(isPresented: $showingArchiveSheet) {
                ArchivedPhotosView(photoService: photoService)
            }
        }
    }
    
    private var loadingView: some View {
        VStack(spacing: 20) {
            Spacer()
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
            Text("비슷한 사진 분석 중... (\(photoService.currentAnalysisIndex)/\(photoService.totalAnalysisCount))")
                .font(.subheadline)
                .foregroundColor(.secondary)
            Spacer()
        }
    }
    
    private var emptyView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            Text("정리할 비슷한 사진이 없어요")
                .font(.headline)
            Button("다시 불러오기") {
                Task { await photoService.fetchAndGroupPhotos() }
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
    }
    
    
    // DayPhotoGroup struct removed (moved to PhotoLibraryService)
    
    // computed properties removed (moved to PhotoLibraryService)
    
    
    private var mainGridView: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(Array(photoService.dayGroups.enumerated()), id: \.element.id) { index, dayGroup in
                    if index > 0 {
                        Color.clear.frame(height: 24)
                    }
                    Section(header: sectionHeader(for: dayGroup.dateLabel, count: dayGroup.similarityGroups.reduce(0) { $0 + $1.assets.count })) {
                        VStack(spacing: 12) {
                        ForEach(dayGroup.similarityGroups) { group in
                            VStack(spacing: 2) {
                                ForEach(chunked(group.assets, size: 3), id: \.self) { rowAssets in
                                    HStack(spacing: 2) {
                                        ForEach(rowAssets, id: \.localIdentifier) { asset in
                                            SelectablePhotoCard(
                                                asset: asset,
                                                isSelected: selection.contains(asset.localIdentifier),
                                                isEditMode: isEditMode
                                            ) {
                                                if isEditMode {
                                                    handleSelection(for: asset.localIdentifier)
                                                } else {
                                                    detailItem = PhotoDetailItem(initialAsset: asset, allAssets: photoService.allDetectedAssets)
                                                }
                                            }
                                        }
                                        
                                        // Fill remaining space if row is not full
                                        if rowAssets.count < 3 {
                                            ForEach(0..<(3 - rowAssets.count), id: \.self) { _ in
                                                Rectangle() // More stable than Color.clear
                                                    .fill(Color.clear)
                                                    .aspectRatio(1, contentMode: .fit)
                                            }
                                        }
                                    }
                                }
                            }
                            
                            if group.id != dayGroup.similarityGroups.last?.id {
                                Rectangle()
                                    .fill(
                                        LinearGradient(
                                            colors: [.clear, Color(uiColor: .separator), .clear],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(height: 1)
                            }
                            }
                        }
                        .padding(.bottom, 12) // Space between groups and next section header
                    }
                }
            }
            .padding(.bottom, 100)
        }
    }
    
    private var mainHeader: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("비슷한 사진들")
                    .font(.system(size: 28, weight: .bold))
                
                Spacer()
                
                HStack(spacing: 12) {
                    // Selection/Action Toggle
                    if !photoService.photoGroups.isEmpty {
                        circularButton(
                            icon: isEditMode ? "trash.fill" : "trash",
                            color: isEditMode ? .red : .blue
                        ) {
                            withAnimation {
                                isEditMode.toggle()
                                if !isEditMode { selection.removeAll() }
                            }
                        }
                    }
                    
                    // Archive Button
                    circularButton(icon: "archivebox", color: .blue) {
                        showingArchiveSheet = true
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 10)
            .padding(.bottom, 0)
        }
        .background {
            ZStack {
                // Background that bleeds into the status bar
                Color.clear
                    .background(.regularMaterial)
                    .ignoresSafeArea(edges: .top)
            }
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.8),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea(edges: .top)
        }
    }
    
    private func circularButton(icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 36, height: 36)
                .background(Color(uiColor: .systemGray6))
                .clipShape(Circle())
        }
    }
    private func sectionHeader(for title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.subheadline.bold())
            Text("\(count)장")
                .font(.subheadline)
                .foregroundColor(.blue)
            Spacer()
        }
        .shadow(color: Color.white.opacity(0.8), radius: 12, x: 1, y: 1)
        .shadow(color: Color.white.opacity(0.8), radius: 4, x: 1, y: 1)
        .padding(.top, 0)
        .padding(.bottom, 10)
        .padding(.horizontal, 16)
    }
    
    private var actionButtons: some View {
        HStack(spacing: 20) {
            // Delete Button (Left)
            Button(action: { deleteSelected() }) {
                HStack {
                    Image(systemName: "trash.fill")
                    Text("삭제")
                }
                .fontWeight(.bold)
                .foregroundColor(.white)
                .padding(.vertical, 16)
                .padding(.horizontal, 24)
                .background(Capsule().fill(Color.red))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            }
            
            // Keep Button (Right)
            Button(action: { archiveSelected() }) {
                HStack {
                    Image(systemName: "archivebox.fill")
                    Text("보관")
                }
                .fontWeight(.bold)
                .foregroundColor(.white)
                .padding(.vertical, 16)
                .padding(.horizontal, 24)
                .background(Capsule().fill(Color.blue))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            }
        }
        .padding(.bottom, 30)
    }
    
    private func archiveSelected() {
        let assetsToArchive = photoService.photoGroups
            .flatMap { $0.assets }
            .filter { selection.contains($0.localIdentifier) }
        
        photoService.archiveAssets(assetsToArchive)
        withAnimation {
            selection.removeAll()
            isEditMode = false
        }
    }
    
    private var deleteButton: some View {
        EmptyView() // Replaced by actionButtons
    }
    
    private func handleSelection(for id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }
    
    private func deleteSelected() {
        let assetsToDelete = photoService.allDetectedAssets
            .filter { selection.contains($0.localIdentifier) }
        
        photoService.deleteAssets(assetsToDelete) { success in
            if success {
                selection.removeAll()
                if photoService.photoGroups.isEmpty {
                    isEditMode = false
                }
            }
        }
    }
    
    // MARK: - Helpers
    private func chunked<T>(_ array: [T], size: Int) -> [[T]] {
        stride(from: 0, to: array.count, by: size).map {
            Array(array[$0 ..< min($0 + size, array.count)])
        }
    }
}

