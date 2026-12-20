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
        private weak var front: UIView?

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
        func uninstall() {
            if let recognizer { container?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            commit = nil
            back = nil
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
        @objc private func track(_ gesture: UIPanGestureRecognizer) {
            guard let container, let back else { return }
            if gesture.state == .began {
                guard let front = container.subviews.last, front !== back else { return }
                self.front = front
                back.translatesAutoresizingMaskIntoConstraints = true
                back.frame = front.frame
                container.insertSubview(back, belowSubview: front)
                apply(0)
            }
            guard let front else { return }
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
                UIView.animate(
                    withDuration: duration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]
                ) {
                    self.apply(finish ? 1 : 0)
                } completion: { _ in
                    back.removeFromSuperview()
                    back.transform = .identity
                    back.alpha = 1
                    for key in ["TabBar", "NavigationBar"] {
                        back.findComponent(key)?.transform = .identity
                        front.findComponent(key)?.transform = .identity
                    }
                    if finish { self.commit?() }
                    self.front = nil
                }
            default: break
            }
        }
    }
#endif
