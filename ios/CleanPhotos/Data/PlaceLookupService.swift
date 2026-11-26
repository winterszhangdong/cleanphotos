import CoreLocation
import Foundation
@preconcurrency import Photos

/// 离线地名查询服务：后台懒加载 `places_v1.bin`，零网络请求，Swift 6 线程安全。
final class PlaceLookupService: @unchecked Sendable {
    static let shared = PlaceLookupService()

    private let lock = NSLock()
    private var loaded = false
    private var index: OfflinePlaceIndex?

    private init() {}

    /// 从资产列表中提取有效 GPS 坐标，并反查主导城市/县区名。
    /// 若整天照片均无定位或离最近记录超过 100 km，返回 nil。
    func resolveDayPlace(assets: [PHAsset]) async -> PlaceName? {
        guard !assets.isEmpty else { return nil }
        let box = UncheckedBox(assets)
        return await Task.detached(priority: .userInitiated) { [weak self] () -> PlaceName? in
            guard let self, let index = self.ensureIndex() else { return nil }
            var coords: [(lat: Double, lon: Double)] = []
            coords.reserveCapacity(min(box.value.count, 64))
            for asset in box.value {
                if Task.isCancelled { return nil }
                guard let loc = asset.location else { continue }
                let coord = loc.coordinate
                if CLLocationCoordinate2DIsValid(coord) {
                    coords.append((coord.latitude, coord.longitude))
                }
            }
            guard !coords.isEmpty, !Task.isCancelled else { return nil }
            return index.dominantPlace(coordinates: coords)
        }.value
    }

    private func ensureIndex() -> OfflinePlaceIndex? {
        lock.lock()
        if loaded {
            let cached = index
            lock.unlock()
            return cached
        }
        lock.unlock()

        let built: OfflinePlaceIndex?
        if let url = Bundle.main.url(forResource: "places_v1", withExtension: "bin"),
           let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
            built = OfflinePlaceIndex(data: data)
        } else {
            built = nil
        }

        lock.lock()
        if !loaded {
            index = built
            loaded = true
        }
        let result = index
        lock.unlock()
        return result
    }
}
