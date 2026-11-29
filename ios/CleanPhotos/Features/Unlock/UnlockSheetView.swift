import SwiftUI

private struct UnlockPresentationScopeKey: EnvironmentKey {
    static let defaultValue: UnlockPresentationScope = .main
}

extension EnvironmentValues {
    var unlockPresentationScope: UnlockPresentationScope {
        get { self[UnlockPresentationScopeKey.self] }
        set { self[UnlockPresentationScopeKey.self] = newValue }
    }
}

/// 暗房风格「一次性买断」底部弹窗。颜色严禁使用琥珀（收藏）或删除红，全部使用暗房中性色系。
struct UnlockSheetView: View {
    let reason: UnlockSheetReason

    @EnvironmentObject private var entitlement: EntitlementStore
    @EnvironmentObject private var library: PhotoLibraryService
    @EnvironmentObject private var freedBytes: FreedBytesStore
    @EnvironmentObject private var language: LanguageStore

    private var chinese: Bool { language.isChineseUI }
    private var status: QuotaStatus { entitlement.status }
    private var isUnlocked: Bool { entitlement.isUnlocked }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: DarkroomDimens.langSheetCorner,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: DarkroomDimens.langSheetCorner,
            style: .continuous
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(UnlockCopy.eyebrow(isUnlocked: isUnlocked, chinese: chinese))
                    .font(DarkroomFonts.plexMono(size: 11))
                    .tracking(0.8)
                    .foregroundStyle(DarkroomColors.dim)
                Spacer(minLength: 12)
                Button {
                    entitlement.dismissUnlock()
                } label: {
                    DarkroomIconView(icon: .close, size: 18)
                        .foregroundStyle(DarkroomColors.dim)
                        .frame(width: DarkroomDimens.minTouch, height: DarkroomDimens.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(entitlement.isBusy)
                .padding(.trailing, -12)
                .accessibilityLabel(UnlockCopy.closeAccessibilityLabel(chinese: chinese))
                .accessibilityIdentifier("unlock-close")
            }

            Text(UnlockCopy.title(status: status, reason: reason, chinese: chinese))
                .font(Font.custom("NotoSansSC-SemiBold", size: 20))
                .foregroundStyle(DarkroomColors.paper)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)

            if entitlement.totalOrganized > 0 {
                achievementCard
                    .padding(.top, 16)
            }

            Text(UnlockCopy.body(status: status, reason: reason, chinese: chinese))
                .font(DarkroomType.body)
                .lineSpacing(5)
                .foregroundStyle(DarkroomColors.dim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            if !isUnlocked {
                Text(UnlockCopy.reassurance(chinese: chinese))
                    .font(Font.custom("NotoSansSC-Regular", size: 12))
                    .lineSpacing(4)
                    .foregroundStyle(DarkroomColors.faint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }

            if let notice = entitlement.notice {
                Text(UnlockCopy.notice(notice, chinese: chinese))
                    .font(Font.custom("NotoSansSC-Regular", size: 12))
                    .foregroundStyle(DarkroomColors.paper)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }

            primaryButton
                .padding(.top, 20)

            if !isUnlocked {
                Button {
                    Task { await entitlement.restorePurchases() }
                } label: {
                    Text(UnlockCopy.restoreButton(chinese: chinese))
                        .font(Font.custom("NotoSansSC-Medium", size: 13))
                        .foregroundStyle(entitlement.isBusy ? DarkroomColors.faint : DarkroomColors.dim)
                        .frame(maxWidth: .infinity, minHeight: DarkroomDimens.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DarkroomButtonStyle())
                .disabled(entitlement.isBusy)
                .padding(.top, 4)
                .accessibilityIdentifier("unlock-restore")
            }
        }
        .padding(.top, 14)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape
                .fill(DarkroomColors.tray)
                .overlay(shape.strokeBorder(DarkroomColors.rim, lineWidth: 1))
                .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("unlock-sheet")
        .task {
            await entitlement.ensureProductLoaded()
        }
    }

    private var achievementCard: some View {
        let organized = entitlement.totalOrganized
        let secondaryStat: (label: String, number: String, unit: String)? = {
            if freedBytes.total > 0 {
                let parts = FileSizeFormatter.parts(freedBytes.total)
                return (UnlockCopy.freedLabel(chinese: chinese), parts.number, parts.unit)
            }
            if library.trashBytes > 0 {
                let parts = FileSizeFormatter.parts(library.trashBytes)
                return (UnlockCopy.readyToFreeLabel(chinese: chinese), parts.number, parts.unit)
            }
            return nil
        }()

        return HStack(spacing: 0) {
            statColumn(
                label: UnlockCopy.sortedLabel(chinese: chinese),
                number: "\(organized)",
                unit: UnlockCopy.sortedUnit(count: organized, chinese: chinese)
            )
            if let secondaryStat {
                Rectangle()
                    .fill(DarkroomColors.rim)
                    .frame(width: 1, height: 32)
                    .padding(.horizontal, 16)
                statColumn(
                    label: secondaryStat.label,
                    number: secondaryStat.number,
                    unit: secondaryStat.unit
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(DarkroomColors.tray2)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(DarkroomColors.rim, lineWidth: 1)
                )
        )
    }

    private func statColumn(label: String, number: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(Font.custom("NotoSansSC-Regular", size: 11))
                .foregroundStyle(DarkroomColors.dim)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(number)
                    .font(DarkroomFonts.schibsted(size: 22, weight: .semibold))
                    .foregroundStyle(DarkroomColors.paper)
                Text(unit)
                    .font(Font.custom("NotoSansSC-Regular", size: 12))
                    .foregroundStyle(DarkroomColors.dim)
            }
        }
    }

    private var primaryButton: some View {
        Button {
            if isUnlocked {
                entitlement.dismissUnlock()
            } else {
                Task { await entitlement.purchase() }
            }
        } label: {
            Group {
                if entitlement.isBusy {
                    ProgressView()
                        .tint(DarkroomColors.room)
                } else {
                    Text(UnlockCopy.primaryCTA(isUnlocked: isUnlocked, displayPrice: entitlement.displayPrice, chinese: chinese))
                        .font(Font.custom("NotoSansSC-SemiBold", size: 14))
                        .foregroundStyle(DarkroomColors.room)
                }
            }
            .frame(maxWidth: .infinity, minHeight: DarkroomDimens.minTouch)
            .background(DarkroomColors.paper, in: Capsule())
        }
        .buttonStyle(DarkroomButtonStyle())
        .disabled(entitlement.isBusy)
        .accessibilityIdentifier("unlock-primary")
    }
}

private struct DarkroomUnlockOverlayModifier: ViewModifier {
    let scope: UnlockPresentationScope

    @EnvironmentObject private var entitlement: EntitlementStore
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSheetVisible: Bool {
        entitlement.presentedSheet?.scope == scope
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if let request = entitlement.presentedSheet, request.scope == scope {
                    ZStack(alignment: .bottom) {
                        DarkroomColors.dialogScrim
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { entitlement.dismissUnlock() }
                            .accessibilityHidden(true)

                        UnlockSheetView(reason: request.reason)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .zIndex(50)
                }
            }
            .overlay(alignment: .bottom) {
                if let toast = entitlement.toast, toast.scope == scope {
                    DarkToast(text: UnlockCopy.toast(toast.kind, chinese: language.isChineseUI))
                        .padding(.bottom, scope == .main ? DarkroomDimens.navBottom + DarkroomDimens.navHeight + 16 : 36)
                        .allowsHitTesting(false)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .zIndex(51)
                }
            }
            .animation(reduceMotion ? nil : DarkroomMotion.menuIn, value: isSheetVisible)
            .animation(reduceMotion ? nil : DarkroomMotion.standard, value: entitlement.toast?.id)
    }
}

extension View {
    func darkroomUnlockOverlay(scope: UnlockPresentationScope) -> some View {
        modifier(DarkroomUnlockOverlayModifier(scope: scope))
    }
}
