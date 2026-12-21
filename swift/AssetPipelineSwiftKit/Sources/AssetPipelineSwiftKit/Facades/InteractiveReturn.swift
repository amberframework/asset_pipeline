#if os(iOS)
    import UIKit

    /// Interactive pop and sheet dismissal share the same progress model.
    /// The backing page is the previous native mount. It is never a bitmap.
    @MainActor final class InteractiveReturn: NSObject, UIGestureRecognizerDelegate {
        typealias S = ComponentStyle
        weak var container: UIView?
        private var back: UIView?
        private var sheet = false
        private var recognizer: UIPanGestureRecognizer?
        private var commit: (() -> Void)?
        private(set) weak var front: UIView?
        private(set) var generation: UInt64 = 0

        func install(in container: UIView, behind page: UIView, sheet: Bool, commit: @escaping () -> Void) {
            uninstall()
            self.container = container
            self.back = page
            self.sheet = sheet
            self.commit = commit
            let pan: UIPanGestureRecognizer
            if sheet {
                pan = UIPanGestureRecognizer(target: self, action: #selector(track(_:)))
            } else {
                let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(track(_:)))
                edge.edges = .left
                pan = edge
            }
            pan.delegate = self
            container.addGestureRecognizer(pan)
            recognizer = pan
        }
        private func restore() {
            guard let front else { return }
            for view in [front, back].compactMap({ $0 }) {
                view.layer.removeAllAnimations()
                view.transform = .identity
                view.alpha = 1
                for key in ["TabBar", "NavigationBar"] {
                    view.findComponent(key)?.transform = .identity
                }
            }
            back?.isHidden = true
            back?.removeFromSuperview()
            self.front = nil
        }

        func uninstall() {
            generation &+= 1
            restore()
            if let recognizer { container?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            commit = nil
            back = nil
            container = nil
        }
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer, let view = container else { return false }
            let velocity = pan.velocity(in: view)
            if sheet {
                return pan.location(in: view).y < view.safeAreaInsets.top + S.fieldHeight
                    && velocity.y > abs(velocity.x)
            }
            return velocity.x > abs(velocity.y)
        }
        private func apply(_ fraction: CGFloat) {
            guard let front, let back else { return }
            if S.reduced {
                front.alpha = 1 - fraction
                return
            }
            let remaining = 1 - fraction
            if sheet {
                front.transform = CGAffineTransform(translationX: 0, y: front.bounds.height * fraction)
                let scale = 1 - 0.06 * remaining
                back.transform = CGAffineTransform(scaleX: scale, y: scale)
            } else {
                front.transform = CGAffineTransform(translationX: front.bounds.width * fraction, y: 0)
                back.transform = CGAffineTransform(translationX: -front.bounds.width * 0.3 * remaining, y: 0)
            }
            if !sheet {
                for key in ["TabBar", "NavigationBar"] {
                    front.findComponent(key)?.transform = CGAffineTransform(
                        translationX: -front.bounds.width * fraction, y: 0)
                    back.findComponent(key)?.transform = CGAffineTransform(
                        translationX: front.bounds.width * 0.3 * remaining, y: 0)
                }
            }
            back.alpha = 1 - 0.1 * remaining
        }
        func begin() {
            generation &+= 1
            restore()
            guard let container, let back, let front = container.subviews.last, front !== back,
                front.bounds.width > 0, front.bounds.height > 0 else { return }
            self.front = front
            back.translatesAutoresizingMaskIntoConstraints = true
            back.frame = front.frame
            back.isHidden = false
            container.insertSubview(back, belowSubview: front)
            apply(0)
        }

        func complete(_ token: UInt64, finish: Bool) {
            guard token == generation, front != nil else { return }
            restore()
            if finish { commit?() }
        }

        @objc private func track(_ gesture: UIPanGestureRecognizer) {
            guard gesture === recognizer, let container else { return }
            if gesture.state == .began { begin() }
            guard let front else { return }
            guard front.bounds.width > 0, front.bounds.height > 0 else {
                restore()
                return
            }
            let delta = gesture.translation(in: container)
            let amount = sheet ? delta.y / front.bounds.height : delta.x / front.bounds.width
            let progress = min(1, max(0, amount))
            switch gesture.state {
            case .changed: apply(progress)
            case .ended, .cancelled, .failed:
                let speed = gesture.velocity(in: container)
                let velocity = sheet ? speed.y : speed.x
                let finish = gesture.state == .ended && (progress + velocity / 3000 > 0.5)
                let remaining = finish ? 1 - progress : progress
                let duration =
                    S.reduced ? S.time("fast") : S.time(sheet ? "sheet" : "push") * max(0.25, remaining)
                let token = generation
                UIView.animate(
                    withDuration: duration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]
                ) {
                    self.apply(finish ? 1 : 0)
                } completion: { _ in
                    self.complete(token, finish: finish)
                }
            default: break
            }
        }
    }
#endif
