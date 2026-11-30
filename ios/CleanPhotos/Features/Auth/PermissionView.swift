import SwiftUI

enum PermissionMode {
    case request
    case denied
}

/// 首次授权使用打包的示意相纸；拒绝后主按钮打开系统设置。
struct PermissionView: View {
    let mode: PermissionMode
    @EnvironmentObject private var library: PhotoLibraryService

    var body: some View {
        ZStack {
            DarkroomColors.room.ignoresSafeArea()
            // 小屏或大字号时可以滚动内容，底部主按钮保持可点。
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }.scrollIndicators(.hidden)
            }
            .padding(.horizontal, 24)

            VStack(spacing: 0) {
                Spacer()
                Button(action: request) {
                    Text(mode == .denied ? "perm_open_settings" : "perm_allow")
                        .font(Font.custom("NotoSansSC-SemiBold", size: 15))
                        .foregroundStyle(DarkroomColors.room)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(DarkroomColors.paper, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("perm-allow")
                .padding(.bottom, 36)
            }
            .padding(.horizontal, 24)
        }
    }

    /// 为底部主按钮和安全区上方的留白预留空间。
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            DevelopingPrintsArt()
                .padding(.top, 32)
            Text("perm_title")
                .font(DarkroomType.permTitle)
                .foregroundStyle(DarkroomColors.paper)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                permissionPromise("perm_item1_title")
                Rectangle().fill(DarkroomColors.rim).frame(height: 1 / UIScreen.main.scale)
                permissionPromise("perm_item2_title")
            }
            .padding(.top, 24)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 104)
    }

    private func request() {
        Task {
            if mode == .denied {
                library.openSystemSettings()
            } else {
                await library.requestAccess()
            }
        }
    }

    private func permissionPromise(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Font.custom("NotoSansSC-Medium", size: 14))
            .foregroundStyle(DarkroomColors.paper)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: DarkroomDimens.minTouch, alignment: .leading)
    }
}

/// Android DevelopingPrintsArt：三张相纸（左 −72/−9°、右 +72/+8°、中上移 8，先画左右再画中间），
/// 每张 4.8s 一轮：0→45% 显影、45→85% 停、85→100% 褪回（draft ease-out），左延迟 300ms、右 600ms。
/// 显影 = brightness 0.05→1、contrast 0.6→1、saturate 0→1；减弱动态效果时停在显影完成。
struct DevelopingPrintsArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var t0 = Date()
    private static let cycle = 4.8
    private static let stops: [(Double, Double)] = [(0, 0), (0.45, 1), (0.85, 1), (1, 0)]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { tl in
            let t = tl.date.timeIntervalSince(t0)
            ZStack(alignment: .top) {
                printCard("PermPrintLeft", p(t, delay: 0.3)).rotationEffect(.degrees(-9)).offset(x: -72)
                printCard("PermPrintRight", p(t, delay: 0.6)).rotationEffect(.degrees(8)).offset(x: 72)
                printCard("PermPrintCenter", p(t, delay: 0)).offset(y: -8)
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(height: 232, alignment: .top)
        .accessibilityHidden(true)
    }

    private func p(_ t: Double, delay: Double) -> Double {
        if reduceMotion { return 1 }
        let local = t - delay
        guard local > 0 else { return 0 }
        let phase = local.truncatingRemainder(dividingBy: Self.cycle) / Self.cycle
        return TutorialTimeline.keyframes(phase, Self.stops)
    }

    private func printCard(_ name: String, _ p: Double) -> some View {
        Image(name)
            .resizable()
            .scaledToFill()
            .frame(width: 108, height: 126)
            .clipped()
            .colorMultiply(Color(white: 0.05 + 0.95 * p))
            .contrast(0.6 + 0.4 * p)
            .saturation(p)
            .padding(.horizontal, 6).padding(.top, 6).padding(.bottom, 20)
            .background(DarkroomColors.printPaper)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: DarkroomColors.printShadow, radius: 16, y: 16)
            .padding(.top, 24)
    }
}
