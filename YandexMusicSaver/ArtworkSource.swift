import Foundation
import ImageIO
import ScreenSaver

/// Preferences for the saver. A custom folder, when set, replaces the Yandex Music cache.
enum SaverPreferences {
    static let bundleIdentifier = "com.denis.yandex-music-screensaver"
    static let folderBookmarkKey = "artworkFolderBookmark"
    static let folderPathKey = "artworkFolderPath"
    static let didChangeNotification = Notification.Name("com.denis.yandex-music-screensaver.defaultsChanged")

    static var defaults: ScreenSaverDefaults? {
        ScreenSaverDefaults(forModuleWithName: bundleIdentifier)
    }

    /// Folder chosen in the options sheet. Nil means "use the Yandex Music cache".
    static func resolvedFolderURL() -> URL? {
        guard let defaults else { return nil }
        if let data = defaults.data(forKey: folderBookmarkKey) {
            var stale = false
            let resolved = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
            if let resolved {
                return resolved
            }
        }
        guard let path = defaults.string(forKey: folderPathKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func save(folderPath: String?, bookmark: Data?) {
        guard let defaults else { return }
        if let bookmark {
            defaults.set(bookmark, forKey: folderBookmarkKey)
        } else {
            defaults.removeObject(forKey: folderBookmarkKey)
        }
        if let folderPath, !folderPath.isEmpty {
            defaults.set(folderPath, forKey: folderPathKey)
        } else {
            defaults.removeObject(forKey: folderPathKey)
        }
        defaults.synchronize()
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

    static func makeBookmark(for url: URL) -> Data? {
        if let data = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            return data
        }
        return try? url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }
}

/// Decoded album art. The shadow is rasterized later, at the size of each tile.
struct CoverImage {
    var image: CGImage
}

/// Decoded covers shared by every `ScreenSaverView` in this process.
/// Each view still keeps its own tile positions.
final class ArtworkLibrary {
    static let shared = ArtworkLibrary()

    private var images: [CoverImage] = []
    private var cacheKey: String?

    func images(limit: Int, maxPixel: Int) -> [CoverImage] {
        let key = "\(sourceToken())|\(limit)|\(maxPixel)"
        if cacheKey != key {
            images = ArtworkSource.load(limit: limit, maxPixel: maxPixel)
            cacheKey = key
        }
        return images
    }

    func invalidate() {
        cacheKey = nil
        images = []
    }

    private func sourceToken() -> String {
        if let folder = SaverPreferences.resolvedFolderURL() {
            return "folder:" + folder.path
        }
        return "yandex-cache"
    }
}

/// Finds square artwork the user already has on disk.
///
/// The desktop app (`ru.yandex.desktop.music`) stores HTTP responses in a Chromium
/// simple-cache directory. Those files have no extensions. The on-disk layout we read is:
/// 24-byte header, then the URL key, then the response body (the image), then an EOF record.
/// Credential stores (Cookies, Local Storage, tokens) are never opened.
enum ArtworkSource {
    private static let simpleCacheMagic: UInt64 = 0xfcfb6d1ba7725c30
    private static let simpleCacheEOF = Data([0xd8, 0x41, 0x0d, 0x97, 0x45, 0x6f, 0xfa, 0xf4])
    private static let headerSize = 24
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "tif", "tiff", "bmp"
    ]

    static func load(limit: Int, maxPixel: Int) -> [CoverImage] {
        let capped = max(1, min(limit, 200))
        if let folder = SaverPreferences.resolvedFolderURL() {
            let images = loadFolder(folder, limit: capped, maxPixel: maxPixel)
            NSLog("YandexMusicSaver: loaded %d cover(s) from folder %@", images.count, folder.path)
            return images
        }
        let images = loadYandexCache(limit: capped, maxPixel: maxPixel)
        NSLog("YandexMusicSaver: loaded %d cover(s) from Yandex Music cache", images.count)
        return images
    }

    // MARK: - Yandex Music cache

    /// Directories that exist on this Mac for the official desktop app.
    /// Names are checked rather than assumed; missing ones are skipped.
    static func yandexCacheDirectories() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let supportNames = [
            "YandexMusic",
            "Yandex.Music",
            "Yandex Music",
            "Яндекс Музыка",
            "ru.yandex.desktop.music"
        ]
        let support = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        let caches = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let containers = home.appendingPathComponent("Library/Containers", isDirectory: true)

        var urls: [URL] = []
        func add(_ url: URL) {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                urls.append(url)
            }
        }

        for name in supportNames {
            add(support.appendingPathComponent(name).appendingPathComponent("Cache/Cache_Data", isDirectory: true))
            add(caches.appendingPathComponent(name, isDirectory: true))
            let container = containers.appendingPathComponent(name, isDirectory: true)
            add(container.appendingPathComponent("Data/Library/Application Support/YandexMusic/Cache/Cache_Data", isDirectory: true))
            add(container.appendingPathComponent("Data/Library/Caches/ru.yandex.desktop.music", isDirectory: true))
        }

        var seen = Set<String>()
        return urls.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private struct CacheCandidate {
        var fileURL: URL
        var identity: String
        var minSide: Int
    }

    private static func loadYandexCache(limit: Int, maxPixel: Int) -> [CoverImage] {
        let directories = yandexCacheDirectories()
        if directories.isEmpty {
            NSLog("YandexMusicSaver: Yandex Music cache directory was not found")
            return []
        }
        NSLog(
            "YandexMusicSaver: scanning %@",
            directories.map(\.path).joined(separator: ", ")
        )

        var best: [String: CacheCandidate] = [:]
        let fm = FileManager.default
        for directory in directories {
            guard let files = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for file in files {
                autoreleasepool {
                    guard let candidate = cacheCandidate(at: file) else { return }
                    if let existing = best[candidate.identity], existing.minSide >= candidate.minSide {
                        return
                    }
                    best[candidate.identity] = candidate
                }
            }
        }

        let ranked = best.values.sorted { $0.minSide > $1.minSide }
        let large = ranked.filter { $0.minSide >= 400 }
        let pool = (large.count >= limit ? large : ranked).shuffled()

        var images: [CoverImage] = []
        images.reserveCapacity(min(limit, pool.count))
        var attempts = 0
        let maxAttempts = max(limit * 6, limit)
        for candidate in pool {
            if images.count >= limit || attempts >= maxAttempts { break }
            attempts += 1
            autoreleasepool {
                if let image = imageFromCacheFile(candidate.fileURL, maxPixel: maxPixel) {
                    images.append(image)
                }
            }
        }
        return images
    }

    /// Reads only the cache header and URL. The body is decoded later, and only for chosen files.
    private static func cacheCandidate(at url: URL) -> CacheCandidate? {
        let name = url.lastPathComponent
        if name.hasSuffix("_s") || name == "index" || name == "index-dir" { return nil }

        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isDirectoryKey])
        if values?.isDirectory == true || values?.isRegularFile == false { return nil }
        if let size = values?.fileSize, size < 2_048 || size > 2_000_000 { return nil }

        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 768), header.count >= headerSize else { return nil }
        guard le64(header, 0) == simpleCacheMagic else { return nil }
        guard le32(header, 8) == 5 else { return nil }
        let keyLength = Int(le32(header, 12))
        guard keyLength > 8, keyLength < 2048, header.count >= headerSize + keyLength else { return nil }

        let keyData = header.subdata(in: headerSize..<(headerSize + keyLength))
        guard let key = String(data: keyData, encoding: .utf8),
              let parsed = squareCoverIdentity(from: key) else { return nil }
        return CacheCandidate(fileURL: url, identity: parsed.identity, minSide: parsed.minSide)
    }

    private static func imageFromCacheFile(_ url: URL, maxPixel: Int) -> CoverImage? {
        guard let data = try? Data(contentsOf: url),
              let payload = imagePayload(in: data) else { return nil }
        return thumbnail(from: payload, maxPixel: maxPixel, minimumSide: 100)
    }

    private static func imagePayload(in data: Data) -> Data? {
        guard data.count > headerSize + 32 else { return nil }
        guard le64(data, 0) == simpleCacheMagic, le32(data, 8) == 5 else { return nil }
        let keyLength = Int(le32(data, 12))
        guard keyLength > 0, keyLength < 4096 else { return nil }
        let start = headerSize + keyLength
        guard start + 32 < data.count else { return nil }

        let looseEnd = max(start, data.count - 24)
        let loose = data.subdata(in: start..<looseEnd)
        if let eof = data.range(of: simpleCacheEOF, in: start..<data.count),
           eof.lowerBound > start + 512 {
            let sliced = data.subdata(in: start..<eof.lowerBound)
            if looksLikeImage(sliced) { return sliced }
        }
        return looksLikeImage(loose) ? loose : nil
    }

    /// Square cover URLs look like `.../get-music-content/.../600x600` on Yandex avatar hosts.
    private static func squareCoverIdentity(from key: String) -> (identity: String, minSide: Int)? {
        guard let http = key.range(of: "https://") ?? key.range(of: "http://") else { return nil }
        let urlString = String(key[http.lowerBound...]).split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        guard let components = URLComponents(string: urlString),
              let host = components.host?.lowercased(),
              host == "avatars.yandex.net" || host == "avatars.mds.yandex.net" else { return nil }

        let last = components.path.split(separator: "/").last.map(String.init) ?? ""
        guard let (width, height) = parsePixelSize(last) else { return nil }
        guard width >= 150, height >= 150 else { return nil }
        let ratio = Double(width) / Double(height)
        guard ratio > 0.90, ratio < 1.12 else { return nil }

        var path = components.path
        let suffix = "/" + last
        if path.hasSuffix(suffix) {
            path.removeLast(suffix.count)
        }
        return (host + path, min(width, height))
    }

    private static func parsePixelSize(_ token: String) -> (Int, Int)? {
        guard let separator = token.firstIndex(of: "x") else { return nil }
        let widthText = token[..<separator]
        let heightText = token[token.index(after: separator)...]
        guard isASCIIDigits(widthText), isASCIIDigits(heightText),
              let width = Int(widthText), let height = Int(heightText) else { return nil }
        return (width, height)
    }

    private static func isASCIIDigits(_ text: Substring) -> Bool {
        !text.isEmpty && text.allSatisfy { $0 >= "0" && $0 <= "9" }
    }

    // MARK: - Custom folder

    private static func loadFolder(_ folder: URL, limit: Int, maxPixel: Int) -> [CoverImage] {
        let accessing = folder.startAccessingSecurityScopedResource()
        defer {
            if accessing { folder.stopAccessingSecurityScopedResource() }
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            NSLog("YandexMusicSaver: artwork folder is not available: %@", folder.path)
            return []
        }

        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        let rootCount = folder.standardizedFileURL.pathComponents.count
        var accepted: [URL] = []
        var seenFingerprints = Set<UInt64>()
        var visited = 0

        while let item = enumerator.nextObject() as? URL {
            visited += 1
            if visited > 8_000 { break }
            if item.standardizedFileURL.pathComponents.count - rootCount > 6 {
                enumerator.skipDescendants()
                continue
            }
            autoreleasepool {
                guard let file = regularImageFile(item) else { return }
                guard let fingerprint = fingerprint(of: file), seenFingerprints.insert(fingerprint).inserted else { return }
                guard let size = pixelSize(of: file), isCoverSize(width: size.w, height: size.h, minimum: 100) else { return }
                accepted.append(file)
            }
            if accepted.count >= max(limit * 3, 80) { break }
        }

        var images: [CoverImage] = []
        for file in accepted.shuffled() {
            if images.count >= limit { break }
            autoreleasepool {
                if let image = thumbnail(from: file, maxPixel: maxPixel, minimumSide: 100) {
                    images.append(image)
                }
            }
        }
        return images
    }

    private static func regularImageFile(_ url: URL) -> URL? {
        guard imageExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        if values?.isSymbolicLink == true || values?.isRegularFile != true { return nil }
        if let size = values?.fileSize, size < 1_500 || size > 20_000_000 { return nil }
        return url
    }

    private static func fingerprint(of url: URL) -> UInt64? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let prefix = try? handle.read(upToCount: 65_536) else { return nil }
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in prefix {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? prefix.count
        hash ^= UInt64(size)
        return hash
    }

    // MARK: - ImageIO

    private static func thumbnail(from url: URL, maxPixel: Int, minimumSide: Int) -> CoverImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return thumbnail(from: source, maxPixel: maxPixel, minimumSide: minimumSide)
    }

    private static func thumbnail(from data: Data, maxPixel: Int, minimumSide: Int) -> CoverImage? {
        guard looksLikeImage(data),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return thumbnail(from: source, maxPixel: maxPixel, minimumSide: minimumSide)
    }

    private static func thumbnail(from source: CGImageSource, maxPixel: Int, minimumSide: Int) -> CoverImage? {
        guard let size = pixelSize(of: source),
              isCoverSize(width: size.w, height: size.h, minimum: minimumSide) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixel),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let side = max(cgImage.width, cgImage.height)
        guard side >= min(minimumSide, maxPixel) else { return nil }
        let ratio = Double(cgImage.width) / Double(max(cgImage.height, 1))
        guard ratio > 0.85, ratio < 1.18 else { return nil }
        return CoverImage(image: cgImage)
    }

    private static func pixelSize(of url: URL) -> (w: Int, h: Int)? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }
        return pixelSize(of: source)
    }

    private static func pixelSize(of source: CGImageSource) -> (w: Int, h: Int)? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = intValue(properties[kCGImagePropertyPixelWidth]),
              let height = intValue(properties[kCGImagePropertyPixelHeight]) else { return nil }
        return (width, height)
    }

    private static func isCoverSize(width: Int, height: Int, minimum: Int) -> Bool {
        guard width >= minimum, height >= minimum else { return false }
        let ratio = Double(width) / Double(height)
        return ratio > 0.85 && ratio < 1.18
    }

    private static func looksLikeImage(_ data: Data) -> Bool {
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return true }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return true }
        if data.starts(with: [0x47, 0x49, 0x46, 0x38]) { return true }
        if data.count >= 12,
           data.starts(with: [0x52, 0x49, 0x46, 0x46]),
           data[8] == 0x57, data[9] == 0x45, data[10] == 0x42, data[11] == 0x50 {
            return true
        }
        if data.count >= 12, data[4] == 0x66, data[5] == 0x74, data[6] == 0x79, data[7] == 0x70 {
            return true
        }
        return false
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    private static func le32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return data.withUnsafeBytes { raw in
            raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }
    }

    private static func le64(_ data: Data, _ offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        return data.withUnsafeBytes { raw in
            raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
        }
    }
}
