import Foundation
import Photos
import Vision
import SwiftUI

final class PhotoAnalyzer: Sendable {
    static let shared = PhotoAnalyzer()
    private let analysisSize = CGSize(width: 64, height: 64)
    private let timeInterval: TimeInterval = 1200
    private let similarityThreshold: Float = 0.5
    
    // MARK: - Core Grouping Logic
    
    /// Groups assets chronologically by time interval
    func groupAssetsByTime(_ assets: [PHAsset]) -> [[PHAsset]] {
        var timeGroups: [[PHAsset]] = []
        var currentAssets: [PHAsset] = []
        
        for asset in assets {
            if let lastAsset = currentAssets.last,
               let lastDate = lastAsset.creationDate,
               let currentDate = asset.creationDate {
                if abs(lastDate.timeIntervalSince(currentDate)) <= timeInterval {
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
        return timeGroups
    }
    
    /// Clusters assets within a time group by visual similarity
    func clusterBySimilarity(assets: [PHAsset], prints: [String: VNFeaturePrintObservation]) -> [[PHAsset]] {
        var groups: [[(PHAsset, VNFeaturePrintObservation)]] = []
        
        for asset in assets {
            guard let featurePrint = prints[asset.localIdentifier] else { continue }
            
            var addedToGroup = false
            for (index, group) in groups.enumerated() {
                var distance: Float = 0
                do {
                    try group[0].1.computeDistance(&distance, to: featurePrint)
                    if distance <= similarityThreshold {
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
    
    // MARK: - Vision Feature Print Generation
    
    func getFeaturePrint(for asset: PHAsset, cache: [String: Data]) async -> VNFeaturePrintObservation? {
        // 1. Check Memory Cache
        if let cachedData = cache[asset.localIdentifier],
           let observation = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: cachedData) {
            return observation
        }
        
        // 2. Generate if not available
        return await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isSynchronous = false
            options.deliveryMode = .fastFormat
            options.isNetworkAccessAllowed = true
            
            PHImageManager.default().requestImage(for: asset, targetSize: analysisSize, contentMode: .aspectFill, options: options) { image, _ in
                guard let image = image else {
                    continuation.resume(returning: nil)
                    return
                }
                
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
    
    func encodePrints(_ prints: [String: VNFeaturePrintObservation]) async -> [String: Data] {
        var encoded: [String: Data] = [:]
        for (id, observation) in prints {
            if let data = try? NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true) {
                encoded[id] = data
            }
        }
        return encoded
    }
}
