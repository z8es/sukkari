import UIKit

/// Small copies of the meals' pictures, on this phone only.
enum MealPhotos {
    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sukkari/meals", isDirectory: true)
    private static let held = NSCache<NSString, UIImage>()
    private static func url(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".jpg") }

    static func save(_ image: UIImage, for id: UUID) {
        guard let d = image.forTravel(420) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? d.write(to: url(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func image(_ id: UUID) -> UIImage? {
        if let i = held.object(forKey: id.uuidString as NSString) { return i }
        guard let i = UIImage(contentsOfFile: url(id).path) else { return nil }
        held.setObject(i, forKey: id.uuidString as NSString)
        return i
    }

    static func remove(_ id: UUID) {
        held.removeObject(forKey: id.uuidString as NSString)
        try? FileManager.default.removeItem(at: url(id))
    }
}
