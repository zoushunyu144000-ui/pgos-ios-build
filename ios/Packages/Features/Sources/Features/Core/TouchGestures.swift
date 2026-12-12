import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// Build 28：排序和左右滑用 UIKit 的手势。
// SwiftUI 的拖动手势放在可以滚动的页面里，手指一按上去就把上下滑吃掉了（「今天要做」按住往上滑，页面不动）。
// 换成系统手势后：没按够时间就移动、或者是往上下滑，手势自己失败，页面照常滚动。

/// 长按后拖动：按住 0.34 秒才开始；没到时间就移动超过 10pt，让给页面滚动
struct LongPressDrag: UIGestureRecognizerRepresentable {
    var enabled = true
    var minimumDuration: TimeInterval = 0.34
    /// 开始时手指在这一行里的位置；返回 false 表示这里不能拖（比如不在把手上）
    var onBegan: (CGPoint?) -> Bool
    var onChanged: (CGSize) -> Void
    var onEnded: () -> Void

    final class Recognizer: UILongPressGestureRecognizer {
        var start = CGPoint.zero
        var accepted = false

        /// 卡片本身是按钮：按钮的按下手势不能把长按拖动挡掉；只有页面滚动能挡
        override func canBePrevented(by preventing: UIGestureRecognizer) -> Bool {
            preventing.view is UIScrollView
        }

        override func shouldRequireFailure(of other: UIGestureRecognizer) -> Bool { false }
    }

    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        let r = Recognizer()
        r.minimumPressDuration = minimumDuration
        r.allowableMovement = 10
        r.isEnabled = enabled
        return r
    }

    func updateUIGestureRecognizer(_ r: Recognizer, context: Context) {
        r.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ r: Recognizer, context: Context) {
        let p = r.location(in: nil)
        switch r.state {
        case .began:
            r.start = p
            let local: CGPoint? = context.converter.localLocation
            r.accepted = onBegan(local)
        case .changed:
            guard r.accepted else { return }
            onChanged(CGSize(width: p.x - r.start.x, height: p.y - r.start.y))
        case .ended, .cancelled, .failed:
            if r.accepted { onEnded() }
            r.accepted = false
        default:
            break
        }
    }
}

/// 左右滑：第一下是上下方向就立刻放弃，交给页面滚动
struct HorizontalSwipe: UIGestureRecognizerRepresentable {
    var onChanged: (CGFloat) -> Void
    var onEnded: (CGFloat) -> Void

    final class Recognizer: UIPanGestureRecognizer {
        private var origin: CGPoint?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            origin = touches.first?.location(in: nil)
            super.touchesBegan(touches, with: event)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            if state == .possible, let o = origin, let p = touches.first?.location(in: nil) {
                let dx = abs(p.x - o.x), dy = abs(p.y - o.y)
                if max(dx, dy) >= 6, dy * 1.2 >= dx {
                    state = .failed
                    return
                }
            }
            super.touchesMoved(touches, with: event)
        }

        override func reset() {
            super.reset()
            origin = nil
        }
    }

    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        let r = Recognizer()
        r.maximumNumberOfTouches = 1
        return r
    }

    func handleUIGestureRecognizerAction(_ r: Recognizer, context: Context) {
        let dx = r.translation(in: nil).x
        switch r.state {
        case .began, .changed: onChanged(dx)
        case .ended: onEnded(dx)
        case .cancelled, .failed: onEnded(0)
        default: break
        }
    }
}
