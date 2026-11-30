import XCTest
import UIKit
import CoreImage
@testable import LumenGallery

final class PhotoEngineTests: XCTestCase {
    let engine = PhotoEngine()
    func fixture(width: Int = 100, height: Int = 120, pixel: (Int, Int) -> [UInt8]) -> CGImage {
        var bytes = [UInt8]()
        for y in 0..<height { for x in 0..<width { bytes.append(contentsOf: pixel(x,y)); bytes.append(255) } }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
    func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width*image.height*4)
        bytes.withUnsafeMutableBytes { memory in
            let ctx = CGContext(data: memory.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }
    @MainActor func testFaceSelectionNeverTintsPhoto() {
        let view = CanvasScrollView()
        view.setImage(UIImage(cgImage: fixture { _,_ in [100,120,140] }))
        let faces = [FaceRegion(rect: CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.4))]
        for selected in [nil, 0] as [Int?] {
            view.setFaces(faces, selected: selected) { _ in }
            let buttons = view.photo.subviews.compactMap { $0 as? UIButton }
            XCTAssertEqual(buttons.count, 1)
            XCTAssertEqual(buttons.first?.backgroundColor, UIColor.clear)
        }
    }
    func testWrinkleSofteningLiftsFineLinesWithoutLiftingFlatSkin() throws {
        let source = fixture(width: 100, height: 120) { x,_ in x == 50 ? [145,115,95] : [180,145,120] }
        let input = CIImage(cgImage: source)
        let result = try engine.softenWrinkles(input, faceWidth: 100, strength: 1)
        let output = pixels(try XCTUnwrap(engine.context.createCGImage(result, from: result.extent)))
        XCTAssertGreaterThan(output[(60*100+50)*4], 145)
        XCTAssertEqual(Int(output[(60*100+10)*4]), 180, accuracy: 1)
    }
    func testWrinkleSofteningOnlyChangesSelectedPortrait() throws {
        let portrait = try groupPortrait()
        let detected = try engine.renderDetails(portrait, recipe: EditRecipe())
        let face = detected.faces[0].rect
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let source = UIGraphicsImageRenderer(size: CGSize(width: portrait.width, height: portrait.height), format: format).image { ctx in
            UIImage(cgImage: portrait).draw(at: .zero)
            UIColor(red: 0.45, green: 0.32, blue: 0.25, alpha: 0.3).setFill()
            for offset in [0.55, 0.60, 0.65] {
                ctx.fill(CGRect(x: (face.minX + face.width*0.22)*Double(portrait.width),
                                y: (face.minY + face.height*offset)*Double(portrait.height),
                                width: face.width*Double(portrait.width)*0.15, height: 1))
            }
        }.cgImage!
        let original = try engine.renderDetails(source, recipe: EditRecipe())
        var recipe = EditRecipe(); recipe.selectedFace = original.faces[0]; recipe.wrinkles = 1
        let output = try engine.renderDetails(source, recipe: recipe)
        assertOnlyLeftPortraitChanged(original.image, output.image, name: "Wrinkles")
    }
    func testRepairDoesNotFlipPhotoOrChangeUntouchedPixels() throws {
        let source = fixture { x,y in [20, UInt8(80+y), UInt8(30+x)] }
        let result = try engine.repair(source, points: [RetouchPoint(x: 0.2, y: 0.2, radius: 0.03, kind: .redEye)])
        XCTAssertTrue(pixels(source) == pixels(result), "Repair changed pixels outside the tapped area or flipped the image")
    }
    func testRedEyeCorrectionTargetsTappedPupilOnly() throws {
        let source = fixture { x,y in
            if abs(x-20) < 5 && (abs(y-20) < 5 || abs(y-90) < 5) { return [220,40,40] }
            return [100,120,140]
        }
        let output = try engine.repair(source, points: [RetouchPoint(x: 20.0/99, y: 20.0/119, radius: 0.06, kind: .redEye)])
        let p = pixels(output)
        XCTAssertLessThan(p[(20*100+20)*4], 60)
        XCTAssertEqual(p[(90*100+20)*4], 220)
        XCTAssertEqual(p[(50*100+50)*4], 100)
    }
    func testSpotFixReplacesSmallBlemishWithoutChangingOtherAreas() throws {
        let source = fixture { x,y in hypot(Double(x-50), Double(y-50)) < 2 ? [30,30,30] : [180,150,130] }
        let output = try engine.repair(source, points: [RetouchPoint(x: 50.0/99, y: 50.0/119, radius: 0.05, kind: .blemish)])
        let p = pixels(output)
        XCTAssertGreaterThan(p[(50*100+50)*4], 160)
        XCTAssertEqual(p[(10*100+10)*4], 180)
    }
    func testCropUsesTopLeftCoordinates() throws {
        let source = fixture { _,y in y < 60 ? [200,30,30] : [30,30,200] }
        var edits = EditRecipe(); edits.crop = CropRegion(x: 0, y: 0, width: 1, height: 0.5)
        let result = try engine.render(source, recipe: edits).0
        XCTAssertEqual(result.width, 100); XCTAssertEqual(result.height, 60)
        let p = pixels(result)
        XCTAssertGreaterThan(p[0], p[2])
    }
    func testQuarterTurnSwapsDimensions() throws {
        let source = fixture { _,_ in [100,120,140] }
        var edits = EditRecipe(); edits.rotation = 1
        let result = try engine.render(source, recipe: edits).0
        XCTAssertEqual(result.width, 120); XCTAssertEqual(result.height, 100)
    }
    func testCropRejectsNonfiniteAndOutOfBounds() throws {
        let source = fixture { _,_ in [100,120,140] }
        var edits = EditRecipe(); edits.crop.x = .nan
        XCTAssertThrowsError(try engine.render(source, recipe: edits))
        edits.crop = CropRegion(x: 0.8, y: 0, width: 0.5, height: 1)
        XCTAssertThrowsError(try engine.render(source, recipe: edits))
    }
    func testMonoFilterRemovesColor() throws {
        let source = fixture { _,_ in [180,80,40] }
        var edits = EditRecipe(); edits.filter = "Mono"
        let p = pixels(try engine.render(source, recipe: edits).0)
        XCTAssertLessThan(abs(Int(p[0])-Int(p[1])), 4)
        XCTAssertLessThan(abs(Int(p[1])-Int(p[2])), 4)
    }
    func testExposureChangesLuminance() throws {
        let source = fixture { _,_ in [80,80,80] }
        let original = pixels(try engine.render(source, recipe: EditRecipe()).0)
        var edits = EditRecipe(); edits.exposure = 1
        let output = pixels(try engine.render(source, recipe: edits).0)
        XCTAssertGreaterThan(output[0], original[0]+15)
    }
    func testNoFaceIsReportedWithoutChangingLocalFaceEdits() throws {
        let source = fixture { _,_ in [100,120,140] }
        var edits = EditRecipe(); edits.smoothness = 0.8; edits.skinTone = 0.5
        let result = try engine.render(source, recipe: edits)
        XCTAssertEqual(result.1, 0)
        XCTAssertEqual(pixels(result.0), pixels(try engine.render(source, recipe: EditRecipe()).0))
    }
    func testUndoRedoAndBranching() {
        var history = EditHistory(), next = EditRecipe()
        history.push(next); next.exposure = 1
        let restored = history.back(from: next)
        XCTAssertEqual(restored, EditRecipe())
        XCTAssertEqual(history.forward(from: restored!), next)
        _ = history.back(from: next)
        history.push(EditRecipe())
        XCTAssertTrue(history.redo.isEmpty)
    }
    func testPortraitDetectionAndLocalizedSkinTone() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "astronaut", withExtension: "png"))
        let source = try engine.decode(Data(contentsOf: url), maxDimension: 512)
        let faces = try engine.detectFaces(source)
        XCTAssertGreaterThan(faces.count, 0, "Public NASA portrait should have a detectable face")
        let baseline = pixels(try engine.render(source, recipe: EditRecipe()).0)
        var edits = EditRecipe(); edits.skinTone = 0.8; edits.smoothness = 0.7
        let (output, count) = try engine.render(source, recipe: edits)
        XCTAssertGreaterThan(count, 0)
        let adjusted = pixels(output)
        let face = try XCTUnwrap(faces.first).boundingBox
        let x = Int(face.midX * Double(source.width)), y = Int((1-face.midY) * Double(source.height))
        var faceDifference = 0, backgroundDifference = 0
        for yy in max(0,y-12)..<min(source.height,y+12) {
            for xx in max(0,x-12)..<min(source.width,x+12) { for c in 0..<3 { let i = (yy*source.width+xx)*4+c; faceDifference += abs(Int(baseline[i])-Int(adjusted[i])) } }
        }
        for yy in (source.height-30)..<source.height {
            for xx in 0..<30 { for c in 0..<3 { let i = (yy*source.width+xx)*4+c; backgroundDifference += abs(Int(baseline[i])-Int(adjusted[i])) } }
        }
        XCTAssertGreaterThan(faceDifference, 500, "Face adjustment should alter the detected face")
        XCTAssertLessThan(backgroundDifference, 100, "Background must stay unchanged")
    }
    func testDecodeNormalizesOrientationAndBoundsLargeImages() throws {
        let source = fixture(width: 300, height: 200) { _,_ in [100,120,140] }
        let data = UIImage(cgImage: source, scale: 1, orientation: .right).jpegData(compressionQuality: 1)!
        let decoded = try engine.decode(data, maxDimension: 150)
        XCTAssertLessThanOrEqual(max(decoded.width, decoded.height), 150)
        XCTAssertGreaterThan(decoded.height, decoded.width)
    }
    func testBodyReshapeNarrowsSelectedAreaAndPreservesOutside() throws {
        let source = fixture(width: 200, height: 200) { x,_ in (80..<120).contains(x) ? [20,20,20] : [220,220,220] }
        var body = BodyReshape(); body.y = 0.5; body.radiusX = 0.45; body.radiusY = 0.35; body.amount = 0.8
        let image = try engine.reshape(CIImage(cgImage: source), body: body, legs: LegStretch())
        let output = try XCTUnwrap(engine.context.createCGImage(image, from: image.extent))
        let p = pixels(output)
        let middleDark = (0..<200).filter { p[(100*200+$0)*4] < 50 }.count
        let topDark = (0..<200).filter { p[$0*4] < 50 }.count
        XCTAssertLessThan(middleDark, 35); XCTAssertEqual(topDark, 40)
        body.amount = -0.5
        let expanded = try engine.reshape(CIImage(cgImage: source), body: body, legs: LegStretch())
        let ep = pixels(try XCTUnwrap(engine.context.createCGImage(expanded, from: expanded.extent)))
        XCTAssertGreaterThan((0..<200).filter { ep[(100*200+$0)*4] < 50 }.count, 40)
    }
    func testLongLegsStretchesOnlySelectedBand() throws {
        let source = fixture(width: 100, height: 200) { _,y in [UInt8(y),UInt8(y),UInt8(y)] }
        var legs = LegStretch(); legs.start = 0.4; legs.end = 0.9; legs.amount = 0.2
        let image = try engine.reshape(CIImage(cgImage: source), body: BodyReshape(), legs: legs)
        let output = try XCTUnwrap(engine.context.createCGImage(image, from: image.extent))
        XCTAssertEqual(output.width, 100); XCTAssertEqual(output.height, 220)
        let p = pixels(output)
        XCTAssertEqual(Int(p[(40*100+50)*4]), 40, accuracy: 1)
        XCTAssertEqual(Int(p[(100*100+50)*4]), 97, accuracy: 2)
        XCTAssertEqual(Int(p[(215*100+50)*4]), 195, accuracy: 1)
    }
    func testBodyGuideCoordinateMappingRoundTrips() {
        var legs = LegStretch(); legs.amount = 0.35
        for sample in 0...100 {
            let value = Double(sample)/100
            XCTAssertEqual(legs.sourceY(legs.displayY(value)), value, accuracy: 0.000001)
        }
    }
    func testBeautyPresetChangesFaceButKeepsBackground() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "astronaut", withExtension: "png"))
        let source = try engine.decode(Data(contentsOf: url), maxDimension: 512)
        var recipe = EditRecipe(); recipe.beauty = 0.7; recipe.glow = 0.4
        let (output, count) = try engine.render(source, recipe: recipe)
        XCTAssertGreaterThan(count, 0)
        let result = pixels(output), baseline = pixels(try engine.render(source, recipe: EditRecipe()).0)
        XCTAssertFalse(result == baseline)
        XCTAssertEqual(Array(result.suffix(512*4*10)), Array(baseline.suffix(512*4*10)))
        for (name, image) in [("Portrait original", source), ("Portrait beauty", output)] {
            let attachment = XCTAttachment(image: UIImage(cgImage: image)); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        }
    }
    func groupPortrait() throws -> CGImage {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "astronaut", withExtension: "png"))
        let image = try XCTUnwrap(UIImage(data: Data(contentsOf: url)))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 512), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: 512, height: 512))
            image.draw(in: CGRect(x: 512, y: 0, width: 512, height: 512))
        }.cgImage!
    }
    func testGroupPhotoRequiresSelectionAndLeavesOtherFaceUntouched() throws {
        let source = try groupPortrait()
        let original = try engine.renderDetails(source, recipe: EditRecipe())
        XCTAssertEqual(original.faces.count, 2); XCTAssertNil(original.selectedIndex)
        var recipe = EditRecipe(); recipe.beauty = 0.8; recipe.glow = 0.5
        let noSelection = try engine.renderDetails(source, recipe: recipe)
        XCTAssertTrue(pixels(noSelection.image) == pixels(original.image), "Never apply beauty to all faces by default")
        recipe.selectedFace = original.faces[0]
        let result = try engine.renderDetails(source, recipe: recipe)
        XCTAssertEqual(result.selectedIndex, 0)
        assertOnlyLeftPortraitChanged(original.image, result.image)
    }
    func assertOnlyLeftPortraitChanged(_ original: CGImage, _ result: CGImage, name: String = "Beauty", file: StaticString = #filePath, line: UInt = #line) {
        let a = pixels(original), b = pixels(result)
        var left = 0, right = 0
        for y in 0..<original.height { for x in 0..<original.width { for c in 0..<3 {
            let i = (y*original.width+x)*4+c, diff = abs(Int(a[i])-Int(b[i]))
            if x < original.width/2 { left += diff } else { right += diff }
        } } }
        XCTAssertGreaterThan(left, 100, "\(name) must change the selected face", file: file, line: line)
        XCTAssertEqual(right, 0, "\(name): unselected portrait changed", file: file, line: line)
    }
    func testEyeNoseAndLipEditsOnlyChangeSelectedFace() throws {
        let source = try groupPortrait(), original = try engine.renderDetails(source, recipe: EditRecipe())
        for (name, key) in [("Eyes", \EditRecipe.eyeSize), ("Nose size", \EditRecipe.noseSize), ("Nose width", \EditRecipe.noseWidth), ("Lips", \EditRecipe.lipFullness)] {
            var recipe = EditRecipe(); recipe.selectedFace = original.faces[0]; recipe[keyPath: key] = 0.8
            let result = try engine.renderDetails(source, recipe: recipe)
            assertOnlyLeftPortraitChanged(original.image, result.image, name: name)
            let allowed = original.faces[0].rect.insetBy(dx: -0.01, dy: -0.01)
            let before = pixels(original.image), after = pixels(result.image)
            var outside = 0
            for y in 0..<source.height { for x in 0..<source.width {
                if !allowed.contains(CGPoint(x: Double(x)/Double(source.width), y: Double(y)/Double(source.height))) {
                    for c in 0..<3 { let i = (y*source.width+x)*4+c; outside += abs(Int(before[i])-Int(after[i])) }
                }
            } }
            XCTAssertEqual(outside, 0, "\(name) changed pixels outside the selected face")
            let attachment = XCTAttachment(image: UIImage(cgImage: result.image)); attachment.name = "Selected face - \(name)"; attachment.lifetime = .keepAlways; add(attachment)
        }
    }
    func testSelectionSurvivesExportResolutionAndDetectionOrderChanges() throws {
        let full = try groupPortrait(), data = UIImage(cgImage: full).pngData()!
        let small = try engine.decode(data, maxDimension: 600)
        let preview = try engine.renderDetails(small, recipe: EditRecipe())
        XCTAssertEqual(preview.faces.count, 2)
        var recipe = EditRecipe(); recipe.selectedFace = preview.faces[1]; recipe.eyeSize = 0.6
        let exported = try engine.renderDetails(full, recipe: recipe)
        XCTAssertEqual(exported.selectedIndex, 1)
        XCTAssertEqual(FaceRegion.selectedIndex(recipe.selectedFace, in: exported.faces.reversed()), 0)
    }
    func testMissingFaceNeverFallsBackToDifferentPerson() {
        let chosen = FaceRegion(rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.25))
        let other = FaceRegion(rect: CGRect(x: 0.65, y: 0.1, width: 0.2, height: 0.25))
        XCTAssertNil(FaceRegion.selectedIndex(chosen, in: [other]))
        XCTAssertNil(FaceRegion.selectedIndex(nil, in: [chosen,other]))
        XCTAssertEqual(FaceRegion.selectedIndex(nil, in: [chosen]), 0)
    }
}
