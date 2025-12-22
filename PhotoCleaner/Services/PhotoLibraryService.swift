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
    
    // Persistent set of IDs the user wants to keep (archive)
    @Published var keptAssetIds: Set<String> = []
    private let keptAssetsKey = "com.photocleaner.keptAssetIds"
    
    // Clustering thresholds
    private let timeInterval: TimeInterval = 1200 // 20 minutes window
    private let similarityThreshold: Float = 0.5 // Standard similarity threshold
    private let analysisSize = CGSize(width: 64, height: 64) // Optimized for speed
    
    // Cache for feature prints: [LocalIdentifier: Data]
    private var featurePrintCache: [String: Data] = [:]
    private let cacheFileName = "feature_print_cache_v2.json"
    
    // Safety: ID to track the current analysis run and prevent ghost updates
    private var activeAnalysisId: UUID?
    
    override init() {
        super.init()
        loadKeptAssets()
        loadCache()
        checkPermission()
        PHPhotoLibrary.shared().register(self)
        
        if permissionStatus == .authorized || permissionStatus == .limited {
            Task {
                await fetchAndGroupPhotos()
            }
        }
    }
    
    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }
    
    // MARK: - Archiving (Keep) Logic
    
    private func loadKeptAssets() {
        if let saved = UserDefaults.standard.stringArray(forKey: keptAssetsKey) {
            keptAssetIds = Set(saved)
        }
    }
    
    private func saveKeptAssets() {
        UserDefaults.standard.set(Array(keptAssetIds), forKey: keptAssetsKey)
    }
    
    func archiveAssets(_ assets: [PHAsset]) {
        let ids = assets.map { $0.localIdentifier }
        keptAssetIds.formUnion(ids)
        saveKeptAssets()
        
        // Immediate Local UI Update (Instant Feedback)
        withAnimation {
            self.photoGroups = self.photoGroups.compactMap { group in
                let updatedAssets = group.assets.filter { !keptAssetIds.contains($0.localIdentifier) }
                // Only keep groups with at least 2 photos
                return updatedAssets.count >= 2 ? PhotoGroup(assets: updatedAssets) : nil
            }
            self.refreshMemoizedData()
        }
        
        // Re-group to ensure consistency
        Task { await fetchAndGroupPhotos(silently: true) }
    }
    
    func unarchiveAssets(_ assets: [PHAsset]) {
        let ids = assets.map { $0.localIdentifier }
        keptAssetIds.subtract(ids)
        saveKeptAssets()
        
        // Re-group to show unarchived photos again
        Task { await fetchAndGroupPhotos(silently: true) }
    }
    
    // MARK: - PHPhotoLibraryChangeObserver
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        // Trigger a silent refresh when the library changes externally
        Task {
            await fetchAndGroupPhotos(silently: true)
        }
    }
    
    func checkPermission() {
        permissionStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }
    
    func requestPermission() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            DispatchQueue.main.async {
                self?.permissionStatus = status
                if status == .authorized || status == .limited {
                    Task {
                        await self?.fetchAndGroupPhotos()
                    }
                }
            }
        }
    }
    
    func fetchAndGroupPhotos(silently: Bool = false) async {
        guard !isLoading else { return }
        
        let runId = UUID()
        self.activeAnalysisId = runId
        
        if !silently {
            self.isLoading = true
        }
        
        defer {
            // Only stop loading if this is still the active run
            if self.activeAnalysisId == runId {
                self.isLoading = false
            }
        }
        
        self.analysisProgress = 0.0
        self.currentAnalysisIndex = 0
        
        // Step 1: Fetch photos and group by time (Fast)
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let allPhotosFetch = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        
        // Filter out archived assets
        var allPhotos: [PHAsset] = []
        allPhotosFetch.enumerateObjects { asset, _, _ in
            if !self.keptAssetIds.contains(asset.localIdentifier) {
                allPhotos.append(asset)
            }
        }
        
        var timeGroups: [[PHAsset]] = []
        var currentAssets: [PHAsset] = []
        
        for asset in allPhotos {
            if let lastAsset = currentAssets.last,
               let lastDate = lastAsset.creationDate,
               let currentDate = asset.creationDate {
                if abs(lastDate.timeIntervalSince(currentDate)) <= self.timeInterval {
                    currentAssets.append(asset)
                } else {
                    if currentAssets.count > 1 { timeGroups.append(currentAssets) }
                    currentAssets = [asset]
                }
            } else {
                currentAssets = [asset]
            }
        }
        if currentAssets.count > 1 { timeGroups.append(currentAssets) }
        
        // --- NEW: Stable Progress Tracking ---
        let allTargetAssets = timeGroups.flatMap { $0 }
        self.totalAnalysisCount = allTargetAssets.count
        self.currentAnalysisIndex = 0
        self.analysisProgress = 0.0
        
        guard !allTargetAssets.isEmpty else {
            self.photoGroups = []
            self.isLoading = false
            return
        }
        
        // 1. Fetch ALL feature prints first (in batches for memory safety)
        let currentCache = self.featurePrintCache
        print("🔍 Starting analysis for \(allTargetAssets.count) photos (RunID: \(runId))")
        let featurePrints = await self.fetchAllFeaturePrints(for: allTargetAssets, runId: runId, cache: currentCache)
        
        // Final safety check: if a new run started while we were analyzing, discard results
        guard self.activeAnalysisId == runId else { return }
        
        // 2. Perform grouping using the fetched prints (Offload heavy work to background)
        let threshold = self.similarityThreshold
        let finalGroups = await Task.detached(priority: .userInitiated) {
            var groups: [PhotoGroup] = []
            for timeGroup in timeGroups {
                let visualSubGroups = PhotoLibraryService.clusterBySimilarity(assets: timeGroup, prints: featurePrints, threshold: threshold)
                for visualGroup in visualSubGroups {
                    if visualGroup.count > 1 {
                        groups.append(PhotoGroup(assets: visualGroup))
                    }
                }
            }
            return groups
        }.value
        
        // Step 3: Update UI on Main Actor
        await MainActor.run {
            if self.activeAnalysisId == runId {
                self.photoGroups = finalGroups
                self.refreshMemoizedData()
            }
        }
        
        // Step 4: Merge new prints into cache and save (on Main Actor)
        let newlyGenerated = featurePrints.filter { currentCache[$0.key] == nil }
        if !newlyGenerated.isEmpty {
            let newPrintsData = await self.encodePrints(newlyGenerated)
            self.featurePrintCache.merge(newPrintsData) { (_, new) in new }
            self.saveCache()
        }
    }
    
    private func refreshMemoizedData() {
        let groups = self.photoGroups
        let dict = Dictionary(grouping: groups) { $0.creationDay }
        
        let sortedDayGroups = dict.keys.sorted(by: >).compactMap { day -> DayPhotoGroup? in
            guard let similarityGroups = dict[day] else { return nil }
            return DayPhotoGroup(
                id: day,
                dateLabel: similarityGroups.first?.dateLabel ?? "",
                similarityGroups: similarityGroups.sorted { ($0.assets.first?.creationDate ?? Date()) > ($1.assets.first?.creationDate ?? Date()) }
            )
        }
        
        self.dayGroups = sortedDayGroups
        self.allDetectedAssets = sortedDayGroups.flatMap { $0.similarityGroups.flatMap { $0.assets } }
    }
    
    private func fetchAllFeaturePrints(for assets: [PHAsset], runId: UUID, cache: [String: Data]) async -> [String: VNFeaturePrintObservation] {
        let totalCount = assets.count
        var results: [String: VNFeaturePrintObservation] = [:]
        
        // Batch size to prevent memory explosion
        let batchSize = 30
        var completedCount = 0
        
        for i in stride(from: 0, to: totalCount, by: batchSize) {
            let end = min(i + batchSize, totalCount)
            let batch = Array(assets[i..<end])
            
            let batchResults = await withTaskGroup(of: (String, VNFeaturePrintObservation?).self) { group in
                for asset in batch {
                    group.addTask {
                        let print = await self.getFeaturePrint(for: asset, cache: cache)
                        return (asset.localIdentifier, print)
                    }
                }
                
                var results: [String: VNFeaturePrintObservation] = [:]
                for await (id, print) in group {
                    if let print = print {
                        results[id] = print
                    }
                }
                return results
            }
            
            results.merge(batchResults) { (current, _) in current }
            completedCount += batch.count
            
            // Update UI Progress
            let currentCompleted = completedCount
            await MainActor.run {
                if self.activeAnalysisId == runId {
                    self.currentAnalysisIndex = currentCompleted
                    if totalCount > 0 {
                        self.analysisProgress = min(1.0, Double(currentCompleted) / Double(totalCount))
                    }
                }
            }
            
            // Check if this run is still active
            let stillActive = await MainActor.run { self.activeAnalysisId == runId }
            if !stillActive { break }
        }
        
        return results
    }
    
    nonisolated static func clusterBySimilarity(assets: [PHAsset], prints: [String: VNFeaturePrintObservation], threshold: Float) -> [[PHAsset]] {
        var groups: [[(PHAsset, VNFeaturePrintObservation)]] = []
        
        for asset in assets {
            guard let featurePrint = prints[asset.localIdentifier] else { continue }
            
            var addedToGroup = false
            for (index, group) in groups.enumerated() {
                var distance: Float = 0
                do {
                    try group[0].1.computeDistance(&distance, to: featurePrint)
                    if distance <= threshold {
                        groups[index].append((asset, featurePrint))
                        addedToGroup = true
                        break
                    }
                } catch { }
            }
            if !addedToGroup { groups.append([(asset, featurePrint)]) }
        }
        
        return groups.map { group in group.map { $0.0 } }
    }
    
    private func getFeaturePrint(for asset: PHAsset, cache: [String: Data]) async -> VNFeaturePrintObservation? {
        // 1. Check Memory Cache (Snapshot)
        if let cachedData = cache[asset.localIdentifier],
           let observation = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: cachedData) {
            return observation
        }
        
        // 2. Generate if not already available using a small thumbnail
        return await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isSynchronous = false
            options.deliveryMode = .fastFormat
            options.isNetworkAccessAllowed = true
            
            // Use analytical size: 64x64 is plenty for feature prints and saves massive RAM
            PHImageManager.default().requestImage(for: asset, targetSize: self.analysisSize, contentMode: .aspectFill, options: options) { image, _ in
                guard let image = image else {
                    continuation.resume(returning: nil)
                    return
                }
                
                // Autoreleasepool ensures Vision observations are cleared quickly
                autoreleasepool {
                    let requestHandler = VNImageRequestHandler(cgImage: image.cgImage!, options: [:])
                    let request = VNGenerateImageFeaturePrintRequest()
                    
                    do {
                        try requestHandler.perform([request])
                        if let observation = request.results?.first as? VNFeaturePrintObservation {
                            continuation.resume(returning: observation)
                        } else {
                            continuation.resume(returning: nil)
                        }
                    } catch {
                        continuation.resume(returning: nil)
                    }
                }
            }
        }
    }

    private func encodePrints(_ prints: [String: VNFeaturePrintObservation]) async -> [String: Data] {
        var encoded: [String: Data] = [:]
        for (id, observation) in prints {
            if let data = try? NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true) {
                encoded[id] = data
            }
        }
        return encoded
    }
    
    // MARK: - Cache Persistence
    private func saveCache() {
        guard let url = getCacheURL() else { return }
        do {
            let data = try JSONEncoder().encode(featurePrintCache)
            try data.write(to: url)
        } catch { print("Failed to save cache: \(error)") }
    }
    
    private func loadCache() {
        guard let url = getCacheURL(), FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let data = try Data(contentsOf: url)
            featurePrintCache = try JSONDecoder().decode([String: Data].self, from: data)
        } catch { print("Failed to load cache: \(error)") }
    }
    
    nonisolated private func getCacheURL() -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent(cacheFileName)
    }
    
    func deleteAssets(_ assets: [PHAsset], completion: @escaping (Bool) -> Void) {
        let deletedIds = Set(assets.map { $0.localIdentifier })
        
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }) { success, error in
            DispatchQueue.main.async {
                if success {
                    // 1. Immediate Local UI Update (Instant Feedback)
                    withAnimation {
                        self.photoGroups = self.photoGroups.compactMap { group in
                            let updatedAssets = group.assets.filter { !deletedIds.contains($0.localIdentifier) }
                            // Only keep groups with at least 2 photos
                            if updatedAssets.count >= 2 {
                                return PhotoGroup(assets: updatedAssets)
                            } else {
                                return nil
                            }
                        }
                    }
                    
                    // 2. Remove from cache
                    for id in deletedIds { self.featurePrintCache.removeValue(forKey: id) }
                    self.saveCache()
                    
                    // 3. Silent background refresh for final consistency
                    Task { await self.fetchAndGroupPhotos(silently: true) }
                }
                completion(success)
            }
        }
    }
}

// Performance-optimized data structures
struct DayPhotoGroup: Identifiable {
    let id: Date
    let dateLabel: String
    let similarityGroups: [PhotoGroup]
}

struct PhotoGroup: Identifiable {
    var id: String { assets.first?.localIdentifier ?? UUID().uuidString }
    let assets: [PHAsset]
    var selection: Set<String> = []
    
    var representativeAsset: PHAsset? { assets.first }
    
    var creationDay: Date {
        guard let date = assets.first?.creationDate else { return Date.distantPast }
        return Calendar.current.startOfDay(for: date)
    }
    
    var dateLabel: String {
        guard let first = assets.first?.creationDate else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy년 M월 d일"
        return formatter.string(from: first)
    }
    
    var dateRangeString: String {
        guard let first = assets.first?.creationDate else { return "" }
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return "\(formatter.string(from: first))"
    }
}
