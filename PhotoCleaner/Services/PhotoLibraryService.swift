import Foundation
import Photos
import SwiftUI
import Combine
import Vision

@MainActor
class PhotoLibraryService: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published var photoGroups: [PhotoGroup] = []
    @Published var permissionStatus: PHAuthorizationStatus = .notDetermined
    @Published var isLoading: Bool = false
    @Published var analysisProgress: Double = 0.0
    @Published var totalAnalysisCount: Int = 0
    @Published var currentAnalysisIndex: Int = 0
    
    // Memoized flattened data for HomeView performance
    @Published var dayGroups: [DayPhotoGroup] = []
    @Published var allDetectedAssets: [PHAsset] = []
    
    // Services
    private let persistence = PersistenceService()
    private let analyzer = PhotoAnalyzer.shared
    
    // Accessors for UI
    var keptAssetIds: Set<String> { persistence.keptAssetIds }
    
    // Safety
    private var activeAnalysisId: UUID?
    private var refreshTask: Task<Void, Never>?
    
    override init() {
        super.init()
        checkPermission()
        PHPhotoLibrary.shared().register(self)
        
        if permissionStatus == .authorized || permissionStatus == .limited {
            Task { await fetchAndGroupPhotos() }
        }
    }
    
    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }
    
    // MARK: - API
    
    func archiveAssets(_ assets: [PHAsset]) {
        let ids = assets.map { $0.localIdentifier }
        persistence.archive(ids)
        
        withAnimation {
            self.photoGroups = self.photoGroups.compactMap { group in
                let updatedAssets = group.assets.filter { !persistence.keptAssetIds.contains($0.localIdentifier) }
                return updatedAssets.count >= 2 ? PhotoGroup(assets: updatedAssets) : nil
            }
            self.refreshMemoizedData()
        }
        Task { await fetchAndGroupPhotos(silently: true) }
    }
    
    func unarchiveAssets(_ assets: [PHAsset]) {
        let ids = assets.map { $0.localIdentifier }
        persistence.unarchive(ids)
        Task { await fetchAndGroupPhotos(silently: true) }
    }
    
    func deleteAssets(_ assets: [PHAsset], completion: @escaping (Bool) -> Void) {
        let deletedIds = Set(assets.map { $0.localIdentifier })
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }) { success, _ in
            DispatchQueue.main.async {
                if success {
                    withAnimation {
                        self.photoGroups = self.photoGroups.compactMap { group in
                            let updatedAssets = group.assets.filter { !deletedIds.contains($0.localIdentifier) }
                            return updatedAssets.count >= 2 ? PhotoGroup(assets: updatedAssets) : nil
                        }
                    }
                    self.persistence.removeFromCache(deletedIds)
                    Task { await self.fetchAndGroupPhotos(silently: true) }
                }
                completion(success)
            }
        }
    }
    
    // MARK: - Core Logic
    
    func fetchAndGroupPhotos(silently: Bool = false) async {
        if silently {
            refreshTask?.cancel()
            refreshTask = Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if Task.isCancelled { return }
                Task.detached(priority: .background) { await self.performFetchAndGroup(runId: UUID(), silently: true) }
            }
            return
        }
        await performFetchAndGroup(runId: UUID(), silently: false)
    }

    private func performFetchAndGroup(runId: UUID, silently: Bool) async {
        guard !isLoading else { return }
        self.activeAnalysisId = runId
        if !silently { self.isLoading = true }
        defer { if self.activeAnalysisId == runId { self.isLoading = false } }
        
        self.analysisProgress = 0.0
        self.currentAnalysisIndex = 0
        
        // 1. Fetch & Filter
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let allPhotosFetch = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        var allPhotos: [PHAsset] = []
        allPhotosFetch.enumerateObjects { asset, _, _ in
            if !self.persistence.keptAssetIds.contains(asset.localIdentifier) { allPhotos.append(asset) }
        }
        
        // 2. Chronological Grouping
        let timeGroups = analyzer.groupAssetsByTime(allPhotos)
        let allTargetAssets = timeGroups.flatMap { $0 }
        self.totalAnalysisCount = allTargetAssets.count
        
        guard !allTargetAssets.isEmpty else {
            self.photoGroups = []
            return
        }
        
        // 3. Visual Analysis
        let featurePrints = await fetchAllFeaturePrints(for: allTargetAssets, runId: runId, silently: silently)
        guard self.activeAnalysisId == runId else { return }
        
        let finalGroups = await Task.detached(priority: .userInitiated) {
            var groups: [PhotoGroup] = []
            for timeGroup in timeGroups {
                let visuals = await PhotoAnalyzer.shared.clusterBySimilarity(assets: timeGroup, prints: featurePrints)
                groups.append(contentsOf: visuals.filter { $0.count > 1 }.map { PhotoGroup(assets: $0) })
            }
            return groups
        }.value
        
        // 4. Update UI
        await MainActor.run {
            if self.activeAnalysisId == runId {
                self.photoGroups = finalGroups
                self.refreshMemoizedData()
            }
        }
        
        // 5. Update Cache
        let newlyGenerated = featurePrints.filter { self.persistence.featurePrintCache[$0.key] == nil }
        if !newlyGenerated.isEmpty {
            let encoded = await analyzer.encodePrints(newlyGenerated)
            self.persistence.featurePrintCache.merge(encoded) { (_, new) in new }
            self.persistence.saveCache()
        }
    }
    
    private func fetchAllFeaturePrints(for assets: [PHAsset], runId: UUID, silently: Bool) async -> [String: VNFeaturePrintObservation] {
        var results: [String: VNFeaturePrintObservation] = [:]
        let batchSize = 30
        for i in stride(from: 0, to: assets.count, by: batchSize) {
            let batch = Array(assets[i..<min(i + batchSize, assets.count)])
            let batchResults = await withTaskGroup(of: (String, VNFeaturePrintObservation?).self) { group in
                for asset in batch {
                    group.addTask { (asset.localIdentifier, await self.analyzer.getFeaturePrint(for: asset, cache: self.persistence.featurePrintCache)) }
                }
                var res: [String: VNFeaturePrintObservation] = [:]
                for await (id, p) in group { if let p = p { res[id] = p } }
                return res
            }
            results.merge(batchResults) { (current, _) in current }
            if !silently {
                await MainActor.run {
                    if self.activeAnalysisId == runId {
                        self.currentAnalysisIndex = results.count
                        self.analysisProgress = Double(results.count) / Double(assets.count)
                    }
                }
            }
            if await MainActor.run(body: { self.activeAnalysisId != runId }) { break }
        }
        return results
    }

    private func refreshMemoizedData() {
        let dict = Dictionary(grouping: photoGroups) { $0.creationDay }
        self.dayGroups = dict.keys.sorted(by: >).compactMap { day -> DayPhotoGroup? in
            guard let groups = dict[day] else { return nil }
            return DayPhotoGroup(
                id: day,
                dateLabel: groups.first?.dateLabel ?? "",
                similarityGroups: groups.sorted { ($0.assets.first?.creationDate ?? Date()) > ($1.assets.first?.creationDate ?? Date()) }
            )
        }
        self.allDetectedAssets = self.dayGroups.flatMap { $0.similarityGroups.flatMap { $0.assets } }
    }
    
    // MARK: - Permissions & Observer
    
    func checkPermission() { permissionStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite) }
    
    func requestPermission() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            DispatchQueue.main.async {
                self?.permissionStatus = status
                if status == .authorized || status == .limited { Task { await self?.fetchAndGroupPhotos() } }
            }
        }
    }
    
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { await fetchAndGroupPhotos(silently: true) }
    }
}

