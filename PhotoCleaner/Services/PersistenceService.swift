import Foundation
import Photos
import Vision
import Combine

@MainActor
class PersistenceService: ObservableObject {
    @Published var keptAssetIds: Set<String> = []
    private let keptAssetsKey = "com.photocleaner.keptAssetIds"
    
    var featurePrintCache: [String: Data] = [:]
    private let cacheFileName = "feature_print_cache_v2.json"
    
    init() {
        loadKeptAssets()
        loadCache()
    }
    
    // MARK: - Archiving (Keep) Logic
    private func loadKeptAssets() {
        if let saved = UserDefaults.standard.stringArray(forKey: keptAssetsKey) {
            keptAssetIds = Set(saved)
        }
    }
    
    func saveKeptAssets() {
        UserDefaults.standard.set(Array(keptAssetIds), forKey: keptAssetsKey)
    }
    
    func archive(_ assetIds: [String]) {
        keptAssetIds.formUnion(assetIds)
        saveKeptAssets()
    }
    
    func unarchive(_ assetIds: [String]) {
        keptAssetIds.subtract(assetIds)
        saveKeptAssets()
    }
    
    // MARK: - Cache Persistence
    func saveCache() {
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
    
    func removeFromCache(_ ids: Set<String>) {
        for id in ids {
            featurePrintCache.removeValue(forKey: id)
        }
        saveCache()
    }
}
