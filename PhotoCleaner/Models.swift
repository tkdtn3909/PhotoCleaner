import Foundation
import Photos

struct DayPhotoGroup: Identifiable {
    let id: Date
    let dateLabel: String
    let similarityGroups: [PhotoGroup]
}

struct PhotoGroup: Identifiable {
    var id: String { assets.first?.localIdentifier ?? UUID().uuidString }
    let assets: [PHAsset]
    var creationDay: Date { Calendar.current.startOfDay(for: assets.first?.creationDate ?? Date.distantPast) }
    var dateLabel: String {
        guard let first = assets.first?.creationDate else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("yyyyMMMMd")
        return formatter.string(from: first)
    }
}

struct PhotoDetailItem: Identifiable {
    var id: String { initialAsset.localIdentifier }
    let initialAsset: PHAsset
    let allAssets: [PHAsset]
}
