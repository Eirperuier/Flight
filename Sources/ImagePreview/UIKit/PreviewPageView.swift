#if canImport(UIKit)
import UIKit

/// One page of the viewer: its still fitted to the screen and the content's view over it; pinch to zoom, and double
/// tap where its host calls `toggleZoom(at:)`. Public for a page of another viewer showing a picture the same way.
/// With no still yet it waits (`WaitingLayout`): the thumbnail's picture at its own size, a spinner under it, a mark
/// in the spinner's place once nothing is coming; the still grows out of the picture as it arrives.
public final class PreviewPageView: UIScrollView, UIScrollViewDelegate {
    public let imageView = UIImageView()
    public var maximumZoomFactor: CGFloat = 4 {
        didSet { updateZoomLimits() }
    }
    private var laidOutSize: CGSize = .zero
    private var imageSize: CGSize = .zero
    /// No still yet: the page waits.
    private(set) var isWaiting = false
    private let standIn = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let mark = UIImageView(image: UIImage(systemName: "exclamationmark.triangle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28)))

    public override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        bouncesZoom = true
        scrollsToTop = false
        imageView.contentMode = .scaleToFill
        imageView.accessibilityIgnoresInvertColors = true
        addSubview(imageView)
        standIn.clipsToBounds = true
        standIn.layer.cornerCurve = .continuous
        standIn.accessibilityIgnoresInvertColors = true
        standIn.isHidden = true
        spinner.color = .white
        mark.tintColor = UIColor(white: 1, alpha: 0.6)
        mark.isHidden = true
        [standIn, spinner, mark].forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public var image: UIImage? { imageView.image }

    private var liveView: UIView?
    /// Its content's view is live (`PreviewContent.isInteractive`): it fills the page and takes the touches,
    /// and the page doesn't zoom.
    public private(set) var isInteractive = false

    /// The content's view, over the still; a live one (`interactive`) over the whole page, the still hidden
    /// under it.
    func setLiveView(_ view: UIView?, interactive: Bool = false) {
        liveView?.removeFromSuperview()
        liveView = view
        isInteractive = interactive && view != nil
        guard let view else { return updateZoomLimits() }
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if isInteractive {
            if isWaiting { stopWaiting(fading: true) }
            resetZoom()
            fit()
            view.frame = CGRect(origin: .zero, size: bounds.size)
            view.isUserInteractionEnabled = true
            addSubview(view)
            imageView.isHidden = true
        } else {
            view.frame = imageView.bounds
            imageView.addSubview(view)
        }
        updateZoomLimits()
    }

    /// Shows the content's still, fitted; `growing` out of the picture it waited with, as it does on screen.
    public func setImage(_ image: UIImage, growing: Bool = false) {
        let waited = isWaiting ? (standIn.image != nil ? standIn.frame : CGRect(origin: spinner.center, size: .zero)) : nil
        if isWaiting { stopWaiting(fading: growing) }
        imageView.image = image
        // Under a live view, the still only flies.
        imageView.isHidden = isInteractive
        let size = image.size
        let sameShape = size.hasArea && imageSize.hasArea
            && abs(size.width / size.height - imageSize.width / imageSize.height) < 0.002
        imageSize = size
        if !sameShape { fit() }
        if growing, let waited { grow(from: waited) }
    }

    /// No still yet: the thumbnail's `picture` (its corners `cornerRadius`) waits, a spinner under it, or a mark
    /// once nothing is coming (`failed`).
    public func wait(showing picture: UIImage?, cornerRadius: CGFloat, failed: Bool) {
        isWaiting = true
        imageView.image = nil
        imageView.isHidden = true
        imageSize = .zero
        fit()
        standIn.layer.removeAllAnimations()
        standIn.image = picture
        standIn.isHidden = picture == nil
        standIn.alpha = 1
        standIn.layer.cornerRadius = cornerRadius
        if failed { spinner.stopAnimating() } else { spinner.startAnimating() }
        mark.isHidden = !failed
        layoutWaiting()
    }

    /// The picture on screen, in `view`: the still, or the thumbnail's while the page waits.
    func shownFrame(in view: UIView) -> CGRect {
        if isInteractive { return convert(CGRect(origin: .zero, size: bounds.size), to: view) }
        return isWaiting ? convert(standIn.frame, to: view) : imageView.convert(imageView.bounds, to: view)
    }

    private func stopWaiting(fading: Bool) {
        isWaiting = false
        imageView.isHidden = false
        spinner.stopAnimating()
        mark.isHidden = true
        guard fading, !standIn.isHidden else { return standIn.isHidden = true }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.standIn.alpha = 0
        } completion: { _ in
            if !self.isWaiting { self.standIn.isHidden = true }
        }
    }

    /// The still from where the page waited (`from`: the picture's rect, or the spinner's point) to its place,
    /// fading in.
    private func grow(from: CGRect) {
        let to = imageView.frame
        guard to.width > 0, to.height > 0 else { return }
        let start = from.size.hasArea ? from.placing(imageSize, .fit) : CGRect(origin: from.origin, size: .zero)
        let scale = max(start.width / to.width, 0.01)
        let moved = CATransform3DMakeAffineTransform(
            CGAffineTransform(translationX: start.midX - to.midX, y: start.midY - to.midY).scaledBy(x: scale, y: scale))
        let spring = CASpringAnimation(perceptualDuration: 0.45, bounce: 0)
        spring.keyPath = "transform"
        spring.fromValue = NSValue(caTransform3D: moved)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.duration = spring.settlingDuration
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.2
        imageView.layer.add(spring, forKey: "preview.grow")
        imageView.layer.add(fade, forKey: "preview.growFade")
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != laidOutSize { fit() }
        if isWaiting { layoutWaiting() }
    }

    private func layoutWaiting() {
        let picture = standIn.image.map { WaitingLayout.picture($0.size, in: bounds) }
        standIn.frame = picture ?? .zero
        spinner.center = WaitingLayout.spinnerCenter(under: picture, in: bounds)
        mark.center = spinner.center
    }

    /// What of the page the screen keeps for itself (the status bar, the home indicator, a camera's side): the
    /// image fits inside the rest, unzoomed; zoomed in, it can go under them.
    var fitInsets: UIEdgeInsets = .zero {
        didSet {
            guard fitInsets != oldValue else { return }
            laidOutSize = .zero
            setNeedsLayout()
        }
    }

    /// Where the image fits, unzoomed.
    private var fitRoom: CGRect { CGRect(origin: .zero, size: bounds.size).inset(by: fitInsets) }

    /// The image's rect on screen when fitted (not zoomed).
    var fittedFrame: CGRect { fitRoom.placing(imageSize, .fit) }

    public var isZoomed: Bool { zoomScale > minimumZoomScale + 0.01 }

    public func resetZoom(animated: Bool = false) {
        if isZoomed { setZoomScale(minimumZoomScale, animated: animated) }
    }

    private func fit() {
        laidOutSize = bounds.size
        zoomScale = 1
        let fitted = fittedFrame
        imageView.frame = CGRect(origin: .zero, size: fitted.size)
        contentSize = fitted.size
        updateZoomLimits()
        centerContent()
        if isInteractive {
            // The live view fills the page, which doesn't move.
            contentSize = bounds.size
            contentInset = .zero
            contentOffset = .zero
            liveView?.frame = CGRect(origin: .zero, size: bounds.size)
        }
    }

    /// Zooming in far enough to fill the screen first, as Photos does; otherwise a fixed step.
    private var doubleTapScale: CGFloat {
        let fitted = fittedFrame
        guard fitted.width > 0, fitted.height > 0 else { return 2.5 }
        let fill = max(bounds.width / fitted.width, bounds.height / fitted.height)
        return fill > 1.25 ? fill : 2.5
    }

    private func updateZoomLimits() {
        minimumZoomScale = 1
        // Nothing to zoom into while it waits.
        maximumZoomScale = isWaiting || isInteractive ? 1 : max(maximumZoomFactor, doubleTapScale)
    }

    /// In the middle of the room the screen leaves while it fits there; larger, in the middle of the page.
    private func centerContent() {
        let room = fitRoom
        func start(_ size: CGFloat, room roomStart: CGFloat, _ roomSize: CGFloat, page: CGFloat) -> CGFloat {
            size <= roomSize ? roomStart + (roomSize - size) / 2 : max((page - size) / 2, 0)
        }
        let x = start(contentSize.width, room: room.minX, room.width, page: bounds.width)
        let y = start(contentSize.height, room: room.minY, room.height, page: bounds.height)
        contentInset = UIEdgeInsets(
            top: y,
            left: x,
            bottom: max(bounds.height - contentSize.height - y, 0),
            right: max(bounds.width - contentSize.width - x, 0)
        )
    }

    /// Double tap: zoom in on the tapped point, or back out.
    public func toggleZoom(at point: CGPoint) {
        guard !isWaiting, !isInteractive else { return }
        if isZoomed {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        let scale = doubleTapScale
        let p = convert(point, to: imageView)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    // Unzoomed, the image has nowhere to scroll: leave the drag to swiping and closing.
    public override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g === panGestureRecognizer, !isZoomed { return false }
        return super.gestureRecognizerShouldBegin(g)
    }

    public func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    public func scrollViewDidZoom(_ scrollView: UIScrollView) { if !isInteractive { centerContent() } }
}
#endif
