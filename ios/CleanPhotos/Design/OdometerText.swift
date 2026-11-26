import SwiftUI

/// 里程表数字（Android `OdometerText`）：右对齐逐位比较，变化的位独立滚动——数值增加向上、减少向下；
/// 位移走 settle 弹簧（0.75 / 400），透明度 150ms Standard；整行裁切。Reduce Motion 下直接换字。
struct OdometerText: View {
    let value: Int64
    let text: String
    var font: Font
    var color: Color
    var tracking: CGFloat = 0
    /// 藏着的时候只换字，不启动逐位滚动。滚动用 TimelineView，藏着空转会占掉翻页弹簧的帧。
    var rolls: Bool = true

    private struct ChangeKey: Equatable {
        let value: Int64
        let text: String
    }

    private struct CharSlot {
        let fromEnd: Int
        let char: Character
        let prev: Character?
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var oldText: String = ""
    @State private var change: Date?
    @State private var direction: Int = 0 // 1 上滚（增加），-1 下滚（减少），0 只淡入淡出

    private static let settleSpan: Double = 0.6

    var body: some View {
        let chars = Array(text)
        let old = Array(oldText)
        let slots: [CharSlot] = chars.enumerated().map { offset, ch in
            let fromEnd = chars.count - offset
            let oldIndex = old.count - fromEnd
            let prev: Character? = old.indices.contains(oldIndex) ? old[oldIndex] : nil
            return CharSlot(fromEnd: fromEnd, char: ch, prev: prev)
        }
        TimelineView(.animation(paused: !rolls || change == nil)) { tl in
            let t = change.map { tl.date.timeIntervalSince($0) } ?? 10
            let q = change == nil ? 1 : SpringToken.settle.value(at: t)
            let fade = change == nil ? 1 : CubicBezier.standard(min(1, t / DarkroomMotion.short))
            HStack(spacing: 0) {
                ForEach(slots, id: \.fromEnd) { slot in
                    let rolling = change != nil && slot.prev != slot.char
                    digit(slot.char, prev: rolling ? slot.prev : nil, rolling: rolling, q: q, fade: fade)
                }
            }
            .clipped()
            .transaction { $0.animation = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(text))
        .onChange(of: rolls) { _, on in
            if !on { change = nil }
        }
        .onChange(of: ChangeKey(value: value, text: text)) { previous, current in
            guard previous.text != current.text else { return }
            guard rolls, !reduceMotion else { change = nil; return }
            direction = current.value > previous.value ? 1 : (current.value < previous.value ? -1 : 0)
            oldText = previous.text
            let start = Date()
            change = start
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleSpan) {
                if change == start { change = nil }
            }
        }
    }

    @ViewBuilder
    private func digit(_ c: Character, prev: Character?, rolling: Bool, q: Double, fade: Double) -> some View {
        let dir = CGFloat(direction)
        Text(String(c))
            .font(font).tracking(tracking).foregroundStyle(color)
            .opacity(rolling ? fade : 1)
            .visualEffect { content, proxy in
                content.offset(y: rolling ? dir * proxy.size.height * CGFloat(1 - q) : 0)
            }
            .overlay {
                if let prev {
                    Text(String(prev))
                        .font(font).tracking(tracking).foregroundStyle(color)
                        .fixedSize()
                        .opacity(1 - fade)
                        .visualEffect { content, proxy in
                            content.offset(y: -dir * proxy.size.height * CGFloat(q))
                        }
                }
            }
    }
}
