import SwiftUI
import UIKit

/// A sideways drag anywhere on the screen this is a background of. UIKit because
/// a SwiftUI `DragGesture` keeps a touch it has claimed, vertical ones too, and
/// a sheet under it then can't be swiped down. Like a scroll view's pan, it
/// cancels the press of a button it starts on.
struct SidewaysPan: UIViewRepresentable {
    var isEnabled = true
    let onChanged: (CGFloat) -> Void
    /// How far it went, and how far it would have coasted.
    let onEnded: (_ translation: CGFloat, _ predicted: CGFloat) -> Void
    let onCancelled: () -> Void

    func makeUIView(context: Context) -> PanAnchorView {
        let pan = HorizontalPanGestureRecognizer(target: context.coordinator,
                                                 action: #selector(Coordinator.pan(_:)))
        pan.bias = 1
        pan.maximumNumberOfTouches = 1
        return PanAnchorView(pan: pan)
    }

    func updateUIView(_ view: PanAnchorView, context: Context) {
        context.coordinator.parent = self
        // Disabled mid-drag, it cancels.
        if view.pan.isEnabled != isEnabled { view.pan.isEnabled = isEnabled }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject {
        var parent: SidewaysPan
        init(parent: SidewaysPan) { self.parent = parent }

        @objc func pan(_ gesture: HorizontalPanGestureRecognizer) {
            let x = gesture.travel
            switch gesture.state {
            case .began, .changed: parent.onChanged(x)
            // A quarter second on, as `DragGesture.predictedEndTranslation`.
            case .ended: parent.onEnded(x, x + gesture.velocity(in: gesture.view).x / 4)
            case .cancelled: parent.onCancelled()
            default: break
            }
        }
    }
}

/// Puts the pan on its screen's own view: a background's view is never hit, and
/// a view over the page would take its taps.
final class PanAnchorView: UIView {
    let pan: UIPanGestureRecognizer

    init(pan: UIPanGestureRecognizer) {
        self.pan = pan
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        pan.view?.removeGestureRecognizer(pan)
        guard window != nil else { return }
        var responder = next
        while let current = responder, !(current is UIViewController) { responder = current.next }
        (responder as? UIViewController)?.view.addGestureRecognizer(pan)
    }
}
