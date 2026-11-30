import Combine
import Foundation
import StoreKit

enum UnlockPresentationScope: Equatable, Hashable, Sendable {
    case main
    case review
    case randomDay
    case similarCompare
}

enum UnlockSheetReason: Equatable, Sendable {
    case manual
    case quotaReached(needed: Int)
}

struct UnlockSheetRequest: Identifiable, Equatable, Sendable {
    let id = UUID()
    let scope: UnlockPresentationScope
    let reason: UnlockSheetReason
}

enum UnlockNoticeKind: Equatable, Sendable {
    case productUnavailable
    case unverified
    case pending
    case purchaseFailed
    case restoreFailed
    case nothingToRestore
}

enum UnlockToastKind: Equatable, Sendable {
    case purchased
    case restored
}

struct UnlockToastMessage: Identifiable, Equatable, Sendable {
    let id = UUID()
    let kind: UnlockToastKind
    let scope: UnlockPresentationScope
}

/// 协调 iOS 免费额度（首赠 200 张 + 次日起每日 15 张）与 StoreKit 2 一次性买断。
@MainActor
final class EntitlementStore: ObservableObject {
    static let fullUnlockProductID = "com.winters.cleanphotos.full_unlock"

    @Published private(set) var isUnlocked: Bool
    @Published private(set) var ledger: CleanupQuotaLedger
    @Published private(set) var displayPrice: String?
    @Published private(set) var isBusy = false
    @Published private(set) var notice: UnlockNoticeKind?
    @Published var presentedSheet: UnlockSheetRequest?
    @Published private(set) var toast: UnlockToastMessage?

    private var product: Product?
    private var updatesTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init() {
        #if DEBUG
        if Self.hasFlag("cpResetQuota") {
            QuotaKeychainStore.deleteLedger()
            QuotaKeychainStore.deleteUnlock()
        }
        #endif

        var loadedLedger = QuotaKeychainStore.loadLedger() ?? CleanupQuotaLedger()
        var loadedUnlock = QuotaKeychainStore.loadCachedUnlock()

        #if DEBUG
        if Self.hasFlag("cpForceUnlocked") {
            loadedUnlock = true
        }
        if let remainingOverride = Self.intArgument("cpQuotaWelcomeRemaining") {
            let clamped = min(CleanupQuotaRules.welcomeLimit, max(0, remainingOverride))
            loadedLedger.welcomeRemaining = clamped
            let todayKey = CleanupQuotaRules.dayKey(for: Date())
            loadedLedger.welcomeExhaustedDateKey = clamped == 0 ? todayKey : nil
            loadedLedger.dailyDateKey = todayKey
            loadedLedger.dailyUsed = 0
            loadedLedger.latestDateKey = todayKey
            if loadedLedger.totalOrganized == 0 {
                loadedLedger.totalOrganized = CleanupQuotaRules.welcomeLimit - clamped
            }
            QuotaKeychainStore.saveLedger(loadedLedger)
        }
        if let dailyUsedOverride = Self.intArgument("cpQuotaDailyUsed") {
            let cal = Calendar.current
            let now = Date()
            let yesterday = cal.date(byAdding: .day, value: -1, to: now) ?? now
            let todayKey = CleanupQuotaRules.dayKey(for: now, calendar: cal)
            let yesterdayKey = CleanupQuotaRules.dayKey(for: yesterday, calendar: cal)
            loadedLedger.welcomeRemaining = 0
            loadedLedger.welcomeExhaustedDateKey = yesterdayKey
            loadedLedger.dailyDateKey = todayKey
            loadedLedger.dailyUsed = max(0, dailyUsedOverride)
            loadedLedger.latestDateKey = todayKey
            if loadedLedger.totalOrganized < CleanupQuotaRules.welcomeLimit {
                loadedLedger.totalOrganized = CleanupQuotaRules.welcomeLimit + loadedLedger.dailyUsed
            }
            QuotaKeychainStore.saveLedger(loadedLedger)
        }
        #endif

        self.ledger = loadedLedger
        self.isUnlocked = loadedUnlock
    }

    var status: QuotaStatus {
        CleanupQuotaRules.status(
            of: ledger,
            todayKey: CleanupQuotaRules.dayKey(for: Date()),
            isUnlocked: isUnlocked
        )
    }

    var totalOrganized: Int { ledger.totalOrganized }

    private var bypassQuotaForAutomation: Bool {
        if PerfDryRun.on || PerfAutoSwipe.count > 0 { return true }
        guard AuditHooks.enabled else { return false }
        let env = ProcessInfo.processInfo.environment
        return env["CLEANPHOTOS_SHOTS"] == "1" || env["CLEANPHOTOS_PART4"] == "1"
    }

    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard !Task.isCancelled else { break }
                await self?.handleTransactionUpdate(result)
            }
        }
        Task { [weak self] in
            await self?.refreshFromAppStore()
        }
    }

    func refreshFromAppStore() async {
        await loadProductIfNeeded()
        await refreshUnlockEntitlement()
    }

    func ensureProductLoaded() async {
        await loadProductIfNeeded()
    }

    func tryConsume(count: Int, now: Date = Date()) -> QuotaConsumeOutcome {
        if bypassQuotaForAutomation {
            return .allowed(ledger: ledger, refund: .none)
        }
        let todayKey = CleanupQuotaRules.dayKey(for: now)
        let outcome = CleanupQuotaRules.consume(
            count: count,
            from: ledger,
            todayKey: todayKey,
            isUnlocked: isUnlocked
        )
        if case .allowed(let nextLedger, _) = outcome {
            ledger = nextLedger
            QuotaKeychainStore.saveLedger(nextLedger)
        }
        return outcome
    }

    func refund(_ refund: QuotaRefund, now: Date = Date()) {
        guard refund.totalCount > 0 else { return }
        let updated = CleanupQuotaRules.refund(
            refund,
            to: ledger,
            todayKey: CleanupQuotaRules.dayKey(for: now)
        )
        ledger = updated
        QuotaKeychainStore.saveLedger(updated)
    }

    func presentUnlock(from scope: UnlockPresentationScope, reason: UnlockSheetReason) {
        notice = nil
        presentedSheet = UnlockSheetRequest(scope: scope, reason: reason)
        Task { [weak self] in
            await self?.loadProductIfNeeded()
        }
    }

    func hasPresentedSheet(in scope: UnlockPresentationScope) -> Bool {
        presentedSheet?.scope == scope
    }

    func dismissUnlock(scope: UnlockPresentationScope) {
        guard presentedSheet?.scope == scope else { return }
        dismissUnlock()
    }

    func dismissUnlock() {
        guard !isBusy else { return }
        notice = nil
        presentedSheet = nil
    }

    func purchase() async {
        guard !isBusy else { return }
        isBusy = true
        notice = nil
        defer { isBusy = false }

        await loadProductIfNeeded()
        guard let product else {
            notice = .productUnavailable
            return
        }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    let scope = presentedSheet?.scope ?? .main
                    await transaction.finish()
                    setUnlocked(true)
                    presentedSheet = nil
                    showToast(.purchased, scope: scope)
                case .unverified:
                    notice = .unverified
                }
            case .userCancelled:
                break
            case .pending:
                notice = .pending
            @unknown default:
                notice = .purchaseFailed
            }
        } catch {
            notice = .purchaseFailed
        }
    }

    func restorePurchases() async {
        guard !isBusy else { return }
        isBusy = true
        notice = nil
        defer { isBusy = false }

        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return
        } catch is CancellationError {
            return
        } catch {
            notice = .restoreFailed
            return
        }

        let scope = presentedSheet?.scope ?? .main
        await refreshUnlockEntitlement()
        if isUnlocked {
            presentedSheet = nil
            showToast(.restored, scope: scope)
        } else {
            notice = .nothingToRestore
        }
    }

    // MARK: - Private

    private func loadProductIfNeeded() async {
        guard product == nil else { return }
        do {
            let products = try await Product.products(for: [Self.fullUnlockProductID])
            if let loaded = products.first(where: { $0.id == Self.fullUnlockProductID }) {
                product = loaded
                displayPrice = loaded.displayPrice
            }
        } catch {
            NSLog("[CleanPhotos] StoreKit load product failed: %@", error.localizedDescription)
        }
    }

    private func refreshUnlockEntitlement() async {
        #if DEBUG
        if Self.hasFlag("cpForceUnlocked") {
            setUnlocked(true)
            return
        }
        #endif
        var active = false
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.fullUnlockProductID, transaction.revocationDate == nil {
                active = true
                break
            }
        }
        setUnlocked(active)
    }

    private func handleTransactionUpdate(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result,
              transaction.productID == Self.fullUnlockProductID else { return }
        let scope = presentedSheet?.scope ?? .main
        await transaction.finish()
        let wasUnlocked = isUnlocked
        await refreshUnlockEntitlement()
        if !wasUnlocked && isUnlocked {
            presentedSheet = nil
            showToast(.purchased, scope: scope)
        }
    }

    private func setUnlocked(_ unlocked: Bool) {
        if isUnlocked != unlocked {
            isUnlocked = unlocked
        }
        QuotaKeychainStore.saveCachedUnlock(unlocked)
    }

    private func showToast(_ kind: UnlockToastKind, scope: UnlockPresentationScope) {
        toastTask?.cancel()
        toast = UnlockToastMessage(kind: kind, scope: scope)
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    #if DEBUG
    private static func hasFlag(_ name: String) -> Bool {
        UserDefaults.standard.bool(forKey: name)
            || ProcessInfo.processInfo.arguments.contains("-\(name)")
    }

    private static func intArgument(_ name: String) -> Int? {
        if UserDefaults.standard.object(forKey: name) != nil {
            return UserDefaults.standard.integer(forKey: name)
        }
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-\(name)"), args.indices.contains(idx + 1) else {
            return nil
        }
        return Int(args[idx + 1])
    }
    #endif
}
