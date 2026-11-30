import SwiftUI

struct PhotoCanvas: UIViewRepresentable {
    let image: UIImage
    var canRetouch: Bool
    var radius: Double
    var faces: [FaceRegion] = []
    var selectedFaceIndex: Int? = nil
    var selectFace: ((Int) -> Void)? = nil
    let tap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> CanvasScrollView {
        let view = CanvasScrollView()
        view.delegate = context.coordinator
        let gesture = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        gesture.delegate = context.coordinator
        view.addGestureRecognizer(gesture)
        view.accessibilityLabel = "Photo preview. Pinch to zoom."
        return view
    }
    func updateUIView(_ view: CanvasScrollView, context: Context) {
        context.coordinator.parent = self
        view.setImage(image)
        view.setFaces(faces, selected: selectedFaceIndex) { [weak coordinator = context.coordinator] index in coordinator?.parent.selectFace?(index) }
    }
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: PhotoCanvas
        init(_ parent: PhotoCanvas) { self.parent = parent }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? CanvasScrollView)?.photo }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { (scrollView as? CanvasScrollView)?.centerPhoto(); (scrollView as? CanvasScrollView)?.layoutFaceButtons() }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view { if current is UIControl { return false }; view = current.superview }
            return true
        }
        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard parent.canRetouch, let scroll = gesture.view as? CanvasScrollView else { return }
            let point = gesture.location(in: scroll.photo), size = scroll.photo.bounds.size
            guard size.width > 0, size.height > 0, scroll.photo.bounds.contains(point) else { return }
            let mark = CAShapeLayer()
            let r = parent.radius * min(size.width, size.height)
            mark.path = UIBezierPath(ovalIn: CGRect(x: point.x-r, y: point.y-r, width: r*2, height: r*2)).cgPath
            mark.fillColor = UIColor.clear.cgColor; mark.strokeColor = UIColor.white.cgColor; mark.lineWidth = 1.5 / scroll.zoomScale
            scroll.photo.layer.addSublayer(mark)
            DispatchQueue.main.asyncAfter(deadline: .now()+0.5) { mark.removeFromSuperlayer() }
            parent.tap(CGPoint(x: point.x/size.width, y: point.y/size.height))
        }
    }
}

final class CanvasScrollView: UIScrollView {
    let photo = UIImageView()
    private var lastBounds = CGSize.zero
    private var needsFit = true
    private var faces: [FaceRegion] = []
    private var faceButtons: [UIButton] = []
    private var onFaceSelect: ((Int) -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear; showsHorizontalScrollIndicator = false; showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never; bouncesZoom = true
        photo.contentMode = .scaleToFill; photo.isUserInteractionEnabled = true; addSubview(photo)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func setImage(_ image: UIImage) {
        if photo.image === image { return }
        let changedSize = photo.image?.size != image.size
        photo.image = image
        if changedSize { needsFit = true; setNeedsLayout() }
    }
    func setFaces(_ faces: [FaceRegion], selected: Int?, onSelect: @escaping (Int) -> Void) {
        self.faces = faces; self.onFaceSelect = onSelect
        if faceButtons.count != faces.count {
            faceButtons.forEach { $0.removeFromSuperview() }; faceButtons = []
            for index in faces.indices {
                let button = UIButton(type: .custom)
                button.tag = index; button.accessibilityIdentifier = "face-\(index+1)"
                button.addTarget(self, action: #selector(faceTapped(_:)), for: .touchUpInside)
                photo.addSubview(button); faceButtons.append(button)
            }
        }
        for (index,button) in faceButtons.enumerated() {
            let active = selected == index
            button.accessibilityLabel = "Select face \(index+1)"
            button.accessibilityValue = active ? "Selected" : "Not selected"
            button.layer.borderColor = (active ? UIColor(red: 0.65, green: 0.94, blue: 0.77, alpha: 1) : UIColor.white).cgColor
            button.backgroundColor = .clear // Selection must never tint the photo.
            button.setTitle(active ? "✓ \(index+1)" : "\(index+1)", for: .normal)
            button.setTitleColor(active ? UIColor(red: 0.65, green: 0.94, blue: 0.77, alpha: 1) : .white, for: .normal)
            button.contentVerticalAlignment = .bottom
            button.titleLabel?.layer.shadowColor = UIColor.black.cgColor; button.titleLabel?.layer.shadowOpacity = 1; button.titleLabel?.layer.shadowRadius = 3
        }
        layoutFaceButtons()
    }
    @objc private func faceTapped(_ button: UIButton) { onFaceSelect?(button.tag) }
    func layoutFaceButtons() {
        guard let image = photo.image else { return }
        let scale = max(zoomScale, 0.001)
        for (index,button) in faceButtons.enumerated() where faces.indices.contains(index) {
            let face = faces[index], size = image.size
            let diameter = max(44/scale, max(face.width*size.width,face.height*size.height)*1.18)
            button.frame = CGRect(x: face.rect.midX*size.width-diameter/2, y: face.rect.midY*size.height-diameter/2, width: diameter, height: diameter)
            button.layer.cornerRadius = diameter/2; button.layer.borderWidth = 2/scale
            button.titleLabel?.font = .systemFont(ofSize: 13/scale, weight: .bold)
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let image = photo.image, bounds.width > 0, bounds.height > 0 else { return }
        if needsFit || lastBounds != bounds.size {
            needsFit = false; lastBounds = bounds.size
            minimumZoomScale = 0.001; maximumZoomScale = 100; zoomScale = 1
            photo.frame = CGRect(origin: .zero, size: image.size); contentSize = image.size
            let scale = min(bounds.width/image.size.width, bounds.height/image.size.height)
            minimumZoomScale = scale; maximumZoomScale = scale*8; zoomScale = scale
            centerPhoto()
            layoutFaceButtons()
        }
    }
    func centerPhoto() {
        let horizontal = max(0, (bounds.width-contentSize.width)/2), vertical = max(0,(bounds.height-contentSize.height)/2)
        let inset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        if contentInset != inset { contentInset = inset }
    }
}
