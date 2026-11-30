import Foundation
import CoreGraphics

struct CropRegion: Codable, Equatable {
    var x = 0.0, y = 0.0, width = 1.0, height = 1.0
    static let full = CropRegion()
    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    var valid: Bool { [x,y,width,height].allSatisfy(\.isFinite) && x >= 0 && y >= 0 && width >= 0.05 && height >= 0.05 && x + width <= 1.00001 && y + height <= 1.00001 }
}
struct RetouchPoint: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case blemish, redEye }
    var id = UUID()
    var x: Double, y: Double, radius: Double
    var kind: Kind
}
struct EditRecipe: Equatable, Codable {
    var rotation = 0
    var crop = CropRegion.full
    var exposure = 0.0, brightness = 0.0, contrast = 1.0, saturation = 1.0
    var warmth = 0.0, shadows = 0.0, highlights = 1.0
    var filter = "Original"
    var smoothness = 0.0, skinTone = 0.0
    var beauty = 0.0, glow = 0.0, wrinkles = 0.0
    var eyeSize = 0.0, noseSize = 0.0, noseWidth = 0.0, lipFullness = 0.0
    var selectedFace: FaceRegion?
    var body = BodyReshape()
    var legs = LegStretch()
    var points: [RetouchPoint] = []
    static let filters = ["Original", "Vivid", "Warm", "Cool", "Mono", "Noir", "Fade", "Chrome"]
    var hasFaceEdits: Bool { wrinkles != 0 || smoothness != 0 || skinTone != 0 || beauty != 0 || glow != 0 || hasFeatureEdits }
    var hasFeatureEdits: Bool { eyeSize != 0 || noseSize != 0 || noseWidth != 0 || lipFullness != 0 }
    func sameGeometry(as other: EditRecipe) -> Bool { rotation == other.rotation && crop == other.crop && body == other.body && legs == other.legs }
}
// Position in the edited photo, normalized from its top-left. Match by overlap, never detector order.
struct FaceRegion: Codable, Equatable {
    var x: Double, y: Double, width: Double, height: Double
    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    init(rect: CGRect) { x = rect.minX; y = rect.minY; width = rect.width; height = rect.height }
    static func selectedIndex(_ reference: FaceRegion?, in faces: [FaceRegion]) -> Int? {
        guard let reference else { return faces.count == 1 ? 0 : nil }
        let box = reference.rect
        guard box.width > 0, box.height > 0 else { return nil }
        let ranked = faces.enumerated().compactMap { index, face -> (Int, Double)? in
            let overlap = box.intersection(face.rect)
            guard !overlap.isNull else { return nil }
            let area = overlap.width*overlap.height
            let union = box.width*box.height + face.width*face.height-area
            let score = area/union
            return score >= 0.4 ? (index,score) : nil
        }.sorted { $0.1 > $1.1 }
        guard let best = ranked.first else { return nil }
        if ranked.count > 1 && best.1-ranked[1].1 < 0.1 { return nil }
        return best.0
    }
}
struct BodyReshape: Equatable, Codable {
    var x = 0.5, y = 0.55, radiusX = 0.28, radiusY = 0.18, amount = 0.0
    var valid: Bool { [x,y,radiusX,radiusY,amount].allSatisfy(\.isFinite) && (0...1).contains(x) && (0...1).contains(y) && (0.05...0.6).contains(radiusX) && (0.05...0.6).contains(radiusY) && (-0.5...0.8).contains(amount) }
}
struct LegStretch: Equatable, Codable {
    var start = 0.48, end = 0.92, amount = 0.0
    var valid: Bool { [start,end,amount].allSatisfy(\.isFinite) && start >= 0 && end <= 1 && end-start >= 0.05 && (0...0.35).contains(amount) }
    var heightScale: Double { 1 + (end-start)*amount }
    func displayY(_ sourceY: Double) -> Double {
        let extra = max(0,min(end-start,sourceY-start))*amount
        return (sourceY+extra)/heightScale
    }
    func sourceY(_ displayY: Double) -> Double {
        let y = displayY*heightScale
        if y < start { return y }
        if y <= end+(end-start)*amount { return start+(y-start)/(1+amount) }
        return y-(end-start)*amount
    }
}
struct EditHistory {
    private(set) var undo: [EditRecipe] = []
    private(set) var redo: [EditRecipe] = []
    mutating func push(_ old: EditRecipe) { undo.append(old); if undo.count > 60 { undo.removeFirst() }; redo.removeAll() }
    mutating func back(from current: EditRecipe) -> EditRecipe? {
        guard let value = undo.popLast() else { return nil }; redo.append(current); return value
    }
    mutating func forward(from current: EditRecipe) -> EditRecipe? {
        guard let value = redo.popLast() else { return nil }; undo.append(current); return value
    }
}
enum EditorFailure: LocalizedError {
    case invalidImage, renderFailed, permission, invalidCrop, invalidShape, selectFace
    var errorDescription: String? {
        switch self {
        case .invalidImage: return "This photo could not be opened. Try a JPEG, HEIC, or PNG photo."
        case .renderFailed: return "The edit could not be rendered. Your original is unchanged."
        case .permission: return "Allow Photos access in Settings to save a copy."
        case .invalidCrop: return "Choose a crop inside the photo."
        case .invalidShape: return "Keep the body guides inside the photo and try a smaller adjustment."
        case .selectFace: return "Choose a face by tapping its circle before applying face edits or saving."
        }
    }
}
