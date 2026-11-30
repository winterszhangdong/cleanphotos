import SwiftUI
import Photos

struct RootView: View {
    @EnvironmentObject private var library: PhotoLibraryService
    @EnvironmentObject private var language: LanguageStore
    @EnvironmentObject private var entitlement: EntitlementStore
    @EnvironmentObject private var compressQueue: VideoCompressQueue
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch library.authorization {
            case .notDetermined:
                PermissionView(mode: .request)
            case .denied, .restricted:
                PermissionView(mode: .denied)
            case .authorized, .limited:
                MainTabView()
            @unknown default:
                PermissionView(mode: .request)
            }
        }
        .environment(\.locale, language.effectiveLocale)
        .onAppear { PerfLog.once("rootAppear", "auth=\(library.authorization.rawValue)") }
        .task {
            compressQueue.attach(library: library)
            library.onQuotaRefund = { [weak entitlement] refund in
                entitlement?.refund(refund)
            }
            SimilarSession.shared.entitlement = entitlement
            entitlement.start()
            await library.refreshAuthorization()
        }
        // 从系统设置改完照片权限回来：不用重开 App；离开活跃状态前刷盘缓存
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await library.refreshAuthorizationIfChanged()
                    await entitlement.refreshFromAppStore()
                }
            } else {
                AssetSizeCache.shared.flushToDiskIfNeeded()
                SimilarDiskCache.shared.flushToDiskIfNeeded()
            }
        }
    }
}
