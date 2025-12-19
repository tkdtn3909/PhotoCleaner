import Foundation
import Photos
import SwiftUI
import Combine
import Vision

class PhotoLibraryService: ObservableObject {
    @Published var photoGroups: [PhotoGroup] = []
    @Published var permissionStatus: PHAuthorizationStatus = .notDetermined
    @Published var isLoading: Bool = false
    @Published var analysisProgress: Double = 0.0
    @Published var totalAnalysisCount: Int = 0
    @Published var currentAnalysisIndex: Int = 0
    
    // Clustering thresholds
    private let timeInterval: TimeInterval = 1200 // 20 minutes window
    private let similarityThreshold: Float = 0.5 // Standard similarity threshold
    private let analysisSize = CGSize(width: 64, height: 64) // Optimized for speed
    
    // Cache for feature prints: [LocalIdentifier: Data]
    private var featurePrintCache: [String: Data] = [:]
    private let cacheFileName = "feature_print_cache_v2.json"
    
    // Safety: ID to track the current analysis run and prevent ghost updates
    private var activeAnalysisId: UUID?
    
    init() {
        loadCache()
        checkPermission()
        if permissionStatus == .authorized || permissionStatus == .limited {
            Task {
                await fetchAndGroupPhotos()
            }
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
    
    @MainActor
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
        let allPhotos = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        
        var timeGroups: [[PHAsset]] = []
        var currentAssets: [PHAsset] = []
        
        allPhotos.enumerateObjects { asset, _, _ in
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
        
        // 1. Fetch ALL feature prints first (in parallel)
        print("🔍 Starting analysis for \(allTargetAssets.count) photos (RunID: \(runId))")
        let featurePrints = await self.fetchAllFeaturePrints(for: allTargetAssets, runId: runId)
        
        // Final safety check: if a new run started while we were analyzing, discard results
        guard self.activeAnalysisId == runId else { return }
        
        // 2. Perform grouping using the fetched prints
        var finalGroups: [PhotoGroup] = []
        for timeGroup in timeGroups {
            let visualSubGroups = self.clusterBySimilarity(assets: timeGroup, prints: featurePrints)
            for visualGroup in visualSubGroups {
                if visualGroup.count > 1 {
                    finalGroups.append(PhotoGroup(assets: visualGroup))
                }
            }
        }
        
        self.photoGroups = finalGroups
        self.saveCache()
    }
    
    private func fetchAllFeaturePrints(for assets: [PHAsset], runId: UUID) async -> [String: VNFeaturePrintObservation] {
        let totalCount = assets.count
        
        return await withTaskGroup(of: (String, VNFeaturePrintObservation?).self) { group in
            for asset in assets {
                group.addTask {
                    let print = await self.getFeaturePrint(for: asset)
                    return (asset.localIdentifier, print)
                }
            }
            
            var results: [String: VNFeaturePrintObservation] = [:]
            var completedCount = 0
            
            for await (id, print) in group {
                completedCount += 1
                let currentCompleted = completedCount
                
                // Only update UI if this is the active run
                await MainActor.run {
                    if self.activeAnalysisId == runId {
                        self.currentAnalysisIndex = currentCompleted
                        if totalCount > 0 {
                            self.analysisProgress = min(1.0, Double(currentCompleted) / Double(totalCount))
                        }
                    }
                }
                
                if let print = print {
                    results[id] = print
                }
            }
            return results
        }
    }
    
    private func clusterBySimilarity(assets: [PHAsset], prints: [String: VNFeaturePrintObservation]) -> [[PHAsset]] {
        var groups: [[(PHAsset, VNFeaturePrintObservation)]] = []
        
        for asset in assets {
            guard let featurePrint = prints[asset.localIdentifier] else { continue }
            
            var addedToGroup = false
            for (index, group) in groups.enumerated() {
                var distance: Float = 0
                do {
                    try group[0].1.computeDistance(&distance, to: featurePrint)
                    if distance <= self.similarityThreshold {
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
    
    private func getFeaturePrint(for asset: PHAsset) async -> VNFeaturePrintObservation? {
        // 1. Check Memory Cache
        if let cachedData = featurePrintCache[asset.localIdentifier],
           let observation = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: cachedData) {
            return observation
        }
        
        // 2. Generate if not cached
        return await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isSynchronous = false
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            
            // Using requestImageDataAndOrientation for more reliable Vision input
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                guard let data = data else {
                    continuation.resume(returning: nil)
                    return
                }
                
                let requestHandler = VNImageRequestHandler(data: data, options: [:])
                let request = VNGenerateImageFeaturePrintRequest()
                
                do {
                    try requestHandler.perform([request])
                    if let observation = request.results?.first as? VNFeaturePrintObservation {
                        if let encoded = try? NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true) {
                            DispatchQueue.main.async {
                                self.featurePrintCache[asset.localIdentifier] = encoded
                            }
                        }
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
    
    private func getCacheURL() -> URL? {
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

struct PhotoGroup: Identifiable {
    let id = UUID()
    let assets: [PHAsset]
    var selection: Set<String> = []
    
    var representativeAsset: PHAsset? { assets.first }
    
    var dateRangeString: String {
        guard let first = assets.first?.creationDate else { return "" }
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return "\(formatter.string(from: first))"
    }
}
