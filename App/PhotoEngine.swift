import UIKit
import CoreImage
import Vision
import ImageIO
import CoreML

struct PhotoRender {
    let image: CGImage
    let faces: [FaceRegion]
    let selectedIndex: Int?
}
private struct FaceAnalysis {
    let box: CGRect
    let contour: [CGPoint]
    let leftEye: [CGPoint], rightEye: [CGPoint], nose: [CGPoint], lips: [CGPoint]
    let leftBrow: [CGPoint], rightBrow: [CGPoint]
    init(_ face: VNFaceObservation, size: CGSize) {
        box = face.boundingBox
        let landmarks = face.landmarks
        contour = landmarks?.faceContour?.pointsInImage(imageSize: size) ?? []
        leftEye = landmarks?.leftEye?.pointsInImage(imageSize: size) ?? []
        rightEye = landmarks?.rightEye?.pointsInImage(imageSize: size) ?? []
        nose = landmarks?.nose?.pointsInImage(imageSize: size) ?? []
        lips = landmarks?.outerLips?.pointsInImage(imageSize: size) ?? []
        leftBrow = landmarks?.leftEyebrow?.pointsInImage(imageSize: size) ?? []
        rightBrow = landmarks?.rightEyebrow?.pointsInImage(imageSize: size) ?? []
    }
}

// All operations run on a serial background queue. No photo is uploaded.
// CIContext is thread-safe; the geometry/landmark cache is guarded by a lock.
final class PhotoEngine: @unchecked Sendable {
    let context = CIContext(options: [.cacheIntermediates: false])
    private let faceLock = NSLock()
    private var faceSource: CGImage?
    private var faceRecipe: EditRecipe?
    private var faceCache: [FaceAnalysis] = []
    private func analyzedFaces(source: CGImage, geometry: CGImage, recipe: EditRecipe) throws -> [FaceAnalysis] {
        faceLock.lock(); defer { faceLock.unlock() }
        if faceSource === source, let faceRecipe, faceRecipe.sameGeometry(as: recipe) { return faceCache }
        // Snapshot all landmark coordinates before constructing further image graphs, and keep
        // the same analysis throughout a slider gesture. Retouch/color edits don't move geometry.
        let size = CGSize(width: geometry.width, height: geometry.height)
        let faces = try detectFaces(geometry).map { FaceAnalysis($0, size: size) }.sorted { $0.box.midX < $1.box.midX }
        faceSource = source; faceRecipe = recipe; faceCache = faces
        return faces
    }
    private static let bodyKernel: CIWarpKernel? = loadKernel("reshapeBody")
    private static let legsKernel: CIWarpKernel? = loadKernel("lengthenLegs")
    private static func loadKernel(_ name: String) -> CIWarpKernel? {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib"), let data = try? Data(contentsOf: url) else { return nil }
        return try? CIWarpKernel(functionName: name, fromMetalLibraryData: data)
    }
    func decode(_ data: Data, maxDimension: Int) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: maxDimension] as CFDictionary) else { throw EditorFailure.invalidImage }
        return image
    }
    func render(_ source: CGImage, recipe: EditRecipe) throws -> (CGImage, Int) {
        let result = try renderDetails(source, recipe: recipe)
        return (result.image, result.faces.count)
    }
    func renderDetails(_ source: CGImage, recipe: EditRecipe) throws -> PhotoRender {
        guard recipe.crop.valid else { throw EditorFailure.invalidCrop }
        var image = CIImage(cgImage: source)
        let turns = ((recipe.rotation % 4) + 4) % 4
        if turns > 0 { image = image.oriented([.up, .right, .down, .left][turns]) }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let size = image.extent.size, c = recipe.crop
        let cropRect = CGRect(x: c.x * size.width, y: (1-c.y-c.height) * size.height, width: c.width * size.width, height: c.height * size.height).integral.intersection(image.extent)
        image = image.cropped(to: cropRect).transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
        image = try reshape(image, body: recipe.body, legs: recipe.legs)
        guard let geometry = context.createCGImage(image, from: image.extent) else { throw EditorFailure.renderFailed }
        let repaired = try repair(geometry, points: recipe.points)
        image = CIImage(cgImage: repaired)
        let faces = try analyzedFaces(source: source, geometry: geometry, recipe: recipe)
        let regions = faces.map { face in FaceRegion(rect: CGRect(x: face.box.minX, y: 1-face.box.maxY, width: face.box.width, height: face.box.height)) }
        let selectedIndex = FaceRegion.selectedIndex(recipe.selectedFace, in: regions)
        if recipe.hasFaceEdits, let selectedIndex {
            let face = faces[selectedIndex]
            if var mask = faceMask(size: image.extent.size, faces: [face]) {
                if recipe.hasFeatureEdits {
                    image = try reshapeFeatures(image, face: face, recipe: recipe)
                    mask = try reshapeFeatures(mask, face: face, recipe: recipe)
                }
                let faceWidth = face.box.width * image.extent.width
                var skin = try softenWrinkles(image, faceWidth: faceWidth, strength: recipe.wrinkles)
                let smoothing = min(1, recipe.smoothness + recipe.beauty*0.45)
                if smoothing > 0 {
                    skin = skin.applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.045 * smoothing, "inputSharpness": 0.6])
                }
                // Tone uses exposure rather than adding white to every skin pixel.
                skin = skin.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: recipe.skinTone * 0.4])
                if recipe.beauty > 0 || recipe.glow > 0 {
                    skin = skin.applyingFilter("CIHighlightShadowAdjust", parameters: ["inputShadowAmount": recipe.beauty*0.08 + recipe.glow*0.12, "inputHighlightAmount": 1.0-recipe.glow*0.12])
                }
                let bounds = CGRect(x: face.box.minX * image.extent.width, y: face.box.minY * image.extent.height,
                                    width: face.box.width * image.extent.width, height: face.box.height * image.extent.height).integral.intersection(image.extent)
                // Bound the custom kernel graph to this face so color conversion cannot
                // introduce rounding changes elsewhere in a group portrait.
                guard let patch = context.createCGImage(skin, from: bounds) else { throw EditorFailure.renderFailed }
                let localSkin = CIImage(cgImage: patch).transformed(by: CGAffineTransform(translationX: bounds.minX, y: bounds.minY))
                image = localSkin.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: image.cropped(to: bounds), kCIInputMaskImageKey: mask.cropped(to: bounds)])
                    .composited(over: image).cropped(to: image.extent)
            }
        }
        image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: recipe.exposure])
        image = image.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: recipe.brightness, kCIInputContrastKey: recipe.contrast, kCIInputSaturationKey: recipe.saturation])
        image = image.applyingFilter("CIHighlightShadowAdjust", parameters: ["inputShadowAmount": recipe.shadows, "inputHighlightAmount": recipe.highlights])
        if recipe.warmth != 0 { image = image.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 6500 + recipe.warmth * 2000, y: 0)]) }
        switch recipe.filter {
        case "Vivid": image = image.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.65])
        case "Warm": image = image.applyingFilter("CIPhotoEffectTransfer")
        case "Cool": image = image.applyingFilter("CIPhotoEffectProcess")
        case "Mono": image = image.applyingFilter("CIPhotoEffectMono")
        case "Noir": image = image.applyingFilter("CIPhotoEffectNoir")
        case "Fade": image = image.applyingFilter("CIPhotoEffectFade")
        case "Chrome": image = image.applyingFilter("CIPhotoEffectChrome")
        default: break
        }
        guard let output = context.createCGImage(image, from: image.extent) else { throw EditorFailure.renderFailed }
        return PhotoRender(image: output, faces: regions, selectedIndex: selectedIndex)
    }
    private static let wrinkleKernel: CIColorKernel? = {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? CIColorKernel(functionName: "softenSkinLines", fromMetalLibraryData: data)
    }()
    func softenWrinkles(_ image: CIImage, faceWidth: CGFloat, strength: Double) throws -> CIImage {
        guard strength > 0 else { return image }
        let softened = image.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(0.7, faceWidth * 0.012)]).cropped(to: image.extent)
        guard let kernel = Self.wrinkleKernel,
              let result = kernel.apply(extent: image.extent, arguments: [image, softened, min(1, strength)]) else { throw EditorFailure.renderFailed }
        return result
    }
    private func reshapeFeatures(_ image: CIImage, face: FaceAnalysis, recipe: EditRecipe) throws -> CIImage {
        let box = face.box, size = image.extent.size
        let faceBounds = CGRect(x: box.minX*size.width, y: box.minY*size.height, width: box.width*size.width, height: box.height*size.height)
        var output = image
        func apply(_ points: [CGPoint], scaleX: Double, scaleY: Double, padding: Double) throws {
            guard scaleX != 0 || scaleY != 0, points.count > 1 else { return }
            let xs = points.map(\.x), ys = points.map(\.y)
            let bounds = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()!-xs.min()!, height: ys.max()!-ys.min()!)
            let rx = max(bounds.width*padding, box.width*size.width*0.08)
            let ry = max(bounds.height*padding, box.height*size.height*0.055)
            output = try warpFeaturePatch(output, center: CGPoint(x: bounds.midX, y: bounds.midY), radius: CGSize(width: rx, height: ry), amount: CGSize(width: scaleX, height: scaleY), limit: faceBounds)
        }
        try apply(face.leftEye, scaleX: recipe.eyeSize*0.45, scaleY: recipe.eyeSize*0.45, padding: 1.1)
        try apply(face.rightEye, scaleX: recipe.eyeSize*0.45, scaleY: recipe.eyeSize*0.45, padding: 1.1)
        try apply(face.nose, scaleX: recipe.noseSize*0.3 + recipe.noseWidth*0.3, scaleY: recipe.noseSize*0.3, padding: 1.0)
        try apply(face.lips, scaleX: recipe.lipFullness*0.12, scaleY: recipe.lipFullness*0.65, padding: 1.0)
        return output
    }
    // Process only a small facial patch with explicit pixel coordinates. The surrounding image is
    // composited unchanged, so no kernel tiling or coordinate transform can move another person.
    private func warpFeaturePatch(_ image: CIImage, center: CGPoint, radius: CGSize, amount: CGSize, limit: CGRect) throws -> CIImage {
        let rect = CGRect(x: center.x-radius.width, y: center.y-radius.height, width: radius.width*2, height: radius.height*2).integral.intersection(limit.integral).intersection(image.extent)
        guard rect.width >= 2, rect.height >= 2 else { return image }
        guard let patch = context.createCGImage(image, from: rect) else { throw EditorFailure.renderFailed }
        let w = patch.width, h = patch.height
        var input = [UInt8](repeating: 0, count: w*h*4)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ok = input.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo) else { return false }
            ctx.draw(patch, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard ok else { throw EditorFailure.renderFailed }
        var pixels = input
        for y in 0..<h { for x in 0..<w {
            let px = rect.minX+Double(x)+0.5, py = rect.maxY-Double(y)-0.5
            let dx = (px-center.x)/radius.width, dy = (py-center.y)/radius.height
            let f = max(0,1-dx*dx-dy*dy)
            guard f > 0 else { continue }
            let sx = min(Double(w-1),max(0,center.x+(px-center.x)/(1+amount.width*f*f)-rect.minX-0.5))
            let sy = min(Double(h-1),max(0,rect.maxY-(center.y+(py-center.y)/(1+amount.height*f*f))-0.5))
            let x0 = Int(sx), y0 = Int(sy), x1 = min(w-1,x0+1), y1 = min(h-1,y0+1)
            let fx = sx-Double(x0), fy = sy-Double(y0)
            for channel in 0..<4 {
                let top = Double(input[(y0*w+x0)*4+channel])*(1-fx)+Double(input[(y0*w+x1)*4+channel])*fx
                let bottom = Double(input[(y1*w+x0)*4+channel])*(1-fx)+Double(input[(y1*w+x1)*4+channel])*fx
                pixels[(y*w+x)*4+channel] = UInt8(min(255,max(0,(top*(1-fy)+bottom*fy).rounded())))
            }
        } }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData), let result = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw EditorFailure.renderFailed }
        return CIImage(cgImage: result).transformed(by: CGAffineTransform(translationX: rect.minX, y: rect.minY)).composited(over: image).cropped(to: image.extent)
    }
    func reshape(_ image: CIImage, body: BodyReshape, legs: LegStretch) throws -> CIImage {
        guard body.valid, legs.valid else { throw EditorFailure.invalidShape }
        var result = image
        let w = image.extent.width, h = image.extent.height
        if body.amount != 0 {
            guard let kernel = Self.bodyKernel, let warped = kernel.apply(extent: image.extent, roiCallback: { _, rect in rect.insetBy(dx: -w*body.radiusX, dy: 0) }, image: result.clampedToExtent(), arguments: [CIVector(x: body.x*w, y: (1-body.y)*h), CIVector(x: body.radiusX*w, y: body.radiusY*h), body.amount]) else { throw EditorFailure.renderFailed }
            result = warped
        }
        if legs.amount > 0 {
            let extent = CGRect(x: 0, y: 0, width: w, height: (h*legs.heightScale).rounded())
            guard let kernel = Self.legsKernel, let warped = kernel.apply(extent: extent, roiCallback: { _, _ in image.extent }, image: result.clampedToExtent(), arguments: [(1-legs.end)*h, (1-legs.start)*h, legs.amount]) else { throw EditorFailure.renderFailed }
            result = warped
        }
        return result
    }
    func detectFaces(_ image: CGImage) throws -> [VNFaceObservation] {
        let request = VNDetectFaceLandmarksRequest()
        request.revision = VNDetectFaceLandmarksRequestRevision3
        request.constellation = .constellation76Points
        #if targetEnvironment(simulator)
        // Simulators don't expose the phone's Neural Engine. Select the supported CPU device.
        for (stage, devices) in try request.supportedComputeStageDevices {
            if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) {
                request.setComputeDevice(cpu, for: stage)
            }
        }
        #endif
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return request.results ?? []
    }
    private func faceMask(size: CGSize, faces: [FaceAnalysis]) -> CIImage? {
        let w = Int(size.width), h = Int(size.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(CGRect(origin: .zero, size: size))
        for face in faces {
            let box = CGRect(x: face.box.minX * size.width, y: face.box.minY * size.height, width: face.box.width * size.width, height: face.box.height * size.height)
            // Follow the observed jaw/cheeks, not the selection circle or face box.
            // Without a reliable contour, skip skin processing rather than tint background.
            guard face.contour.count >= 5, let first = face.contour.first, let last = face.contour.last else { continue }
            let path = CGMutablePath()
            path.move(to: first)
            for point in face.contour.dropFirst() { path.addLine(to: point) }
            let forehead = box.maxY - box.height * 0.05
            path.addCurve(to: first,
                          control1: CGPoint(x: last.x, y: forehead),
                          control2: CGPoint(x: first.x, y: forehead))
            path.closeSubpath()
            ctx.setFillColor(gray: 1, alpha: 1); ctx.addPath(path); ctx.fillPath()
            // Preserve eyes, brows and lips when smoothing/tinting the face.
            for points in [face.leftEye, face.rightEye, face.lips, face.leftBrow, face.rightBrow] {
                guard let first = points.first else { continue }
                var bounds = CGRect(origin: first, size: .zero)
                for point in points { bounds = bounds.union(CGRect(origin: point, size: CGSize(width: 1, height: 1))) }
                ctx.setFillColor(gray: 0, alpha: 1); ctx.fillEllipse(in: bounds.insetBy(dx: -box.width * 0.025, dy: -box.height * 0.02))
            }
        }
        guard let cg = ctx.makeImage() else { return nil }
        let support = CIImage(cgImage: cg)
        let faceWidth = faces.map { $0.box.width * size.width }.min() ?? 100
        let feathered = support.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(0.5, faceWidth * 0.015)])
        // Feather inward only: no halo outside the face or inside protected features.
        return feathered.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: support])
            .cropped(to: CGRect(origin: .zero, size: size))
    }
    // Local patch repair with a feathered boundary, and red-channel correction confined to a tapped pupil.
    func repair(_ image: CGImage, points: [RetouchPoint]) throws -> CGImage {
        guard !points.isEmpty else { return image }
        let w = image.width, h = image.height, stride = w * 4
        var pixels = [UInt8](repeating: 0, count: stride * h)
        let ok = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard ok else { throw EditorFailure.renderFailed }
        for point in points {
            guard point.x.isFinite, point.y.isFinite, point.radius.isFinite, (0...1).contains(point.x), (0...1).contains(point.y), point.radius > 0 else { continue }
            let cx = Int(point.x * Double(w-1)), cy = Int(point.y * Double(h-1))
            let radius = max(2, min(Int(point.radius * Double(min(w,h))), min(w,h)/5))
            let original = pixels
            var offset = (x: 0, y: 0), best = Double.infinity
            if point.kind == .blemish {
                for direction in 0..<8 {
                    let angle = Double(direction) * .pi / 4
                    let dx = Int(cos(angle) * Double(radius) * 2.5), dy = Int(sin(angle) * Double(radius) * 2.5)
                    guard cx+dx-radius >= 0, cy+dy-radius >= 0, cx+dx+radius < w, cy+dy+radius < h else { continue }
                    var cost = 0.0
                    for sample in 0..<24 {
                        let a = Double(sample) * .pi / 12
                        let x = min(w-1,max(0,cx+Int(cos(a)*Double(radius)))), y = min(h-1,max(0,cy+Int(sin(a)*Double(radius))))
                        let sx = min(w-1,max(0,x+dx)), sy = min(h-1,max(0,y+dy))
                        for c in 0..<3 { let diff = Double(original[(y*w+x)*4+c])-Double(original[(sy*w+sx)*4+c]); cost += diff*diff }
                    }
                    if cost < best { best = cost; offset = (dx,dy) }
                }
            }
            for y in max(0,cy-radius)...min(h-1,cy+radius) {
                for x in max(0,cx-radius)...min(w-1,cx+radius) {
                    let d = hypot(Double(x-cx),Double(y-cy))/Double(radius)
                    guard d < 1 else { continue }
                    let index = (y*w+x)*4
                    let blend = min(1, (1-d)/0.35)
                    if point.kind == .redEye {
                        let red = Double(original[index]), green = Double(original[index+1]), blue = Double(original[index+2])
                        if red > max(green,blue)*1.35 && red > 45 {
                            pixels[index] = UInt8(max(0,min(255,red*(1-blend)+((green+blue)/2)*blend)))
                        }
                    } else if best.isFinite {
                        let source = ((y+offset.y)*w+x+offset.x)*4
                        for c in 0..<3 { pixels[index+c] = UInt8(Double(original[index+c])*(1-blend)+Double(original[source+c])*blend) }
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData), let output = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw EditorFailure.renderFailed }
        return output
    }
}
