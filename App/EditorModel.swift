import SwiftUI

@MainActor final class EditorModel: ObservableObject {
    @Published var recipe = EditRecipe()
    @Published var preview: UIImage?
    @Published var original: UIImage?
    @Published var rendering = false
    @Published var saving = false
    @Published var error: String?
    @Published var notice = ""
    @Published var faceCount: Int?
    @Published var faces: [FaceRegion] = []
    @Published var history = EditHistory()
    private let queue = DispatchQueue(label: "gallery.render", qos: .userInitiated)
    private let engine = PhotoEngine()
    private var source: CGImage?
    private var data: Data?
    private var generation = 0
    private var pending: DispatchWorkItem?
    private var sliderStart: EditRecipe?
    private var savedRecipe: EditRecipe?
    var selectedFaceIndex: Int? { FaceRegion.selectedIndex(recipe.selectedFace, in: faces) }
    var needsFaceSelection: Bool { !faces.isEmpty && selectedFaceIndex == nil }
    var hasUnsavedEdits: Bool {
        var current = recipe, saved = savedRecipe ?? EditRecipe()
        if !current.hasFaceEdits { current.selectedFace = nil }
        if !saved.hasFaceEdits { saved.selectedFace = nil }
        return current != saved
    }
    func selectFace(_ index: Int) {
        guard faces.indices.contains(index) else { return }
        change { $0.selectedFace = faces[index] }
    }
    func load(_ data: Data) {
        self.data = data; rendering = true
        let engine = self.engine
        queue.async {
            do {
                let image = try engine.decode(data, maxDimension: 1500)
                Task { @MainActor in
                    self.source = image; self.original = UIImage(cgImage: image); self.preview = self.original; self.rendering = false
                    self.schedule()
                }
            } catch { Task { @MainActor in self.error = error.localizedDescription; self.rendering = false } }
        }
    }
    func change(_ update: (inout EditRecipe) -> Void) {
        let old = recipe; update(&recipe)
        if !old.sameGeometry(as: recipe) { recipe.selectedFace = nil; faces = []; faceCount = nil }
        guard old != recipe else { return }; history.push(old); schedule()
    }
    func sliderEditing(_ editing: Bool) {
        if editing { sliderStart = recipe }
        else { if let old = sliderStart, old != recipe { history.push(old) }; sliderStart = nil }
    }
    func undo() { if let value = history.back(from: recipe) { if !recipe.sameGeometry(as: value) { faces = []; faceCount = nil }; recipe = value; schedule() } }
    func redo() { if let value = history.forward(from: recipe) { if !recipe.sameGeometry(as: value) { faces = []; faceCount = nil }; recipe = value; schedule() } }
    func schedule() {
        guard let source else { return }
        pending?.cancel(); generation += 1
        let revision = generation, edits = recipe, engine = self.engine
        rendering = true
        let job = DispatchWorkItem { [weak self] in
            do {
                let result = try engine.renderDetails(source, recipe: edits)
                Task { @MainActor [weak self] in
                    guard let self, revision == self.generation else { return }
                    self.preview = UIImage(cgImage: result.image); self.faces = result.faces; self.faceCount = result.faces.count
                    if self.recipe.selectedFace == nil, result.faces.count == 1 { self.recipe.selectedFace = result.faces[0] }
                    self.rendering = false
                }
            } catch { Task { @MainActor [weak self] in if let self, revision == self.generation { self.error = error.localizedDescription; self.rendering = false } } }
        }
        pending = job; queue.asyncAfter(deadline: .now() + 0.12, execute: job)
    }
    func cropSource() async throws -> UIImage {
        guard let source else { throw EditorFailure.invalidImage }
        var edits = EditRecipe(); edits.rotation = recipe.rotation
        let engine = self.engine
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { do { continuation.resume(returning: UIImage(cgImage: try engine.render(source, recipe: edits).0)) } catch { continuation.resume(throwing: error) } }
        }
    }
    func bodySource() async throws -> UIImage {
        guard let source else { throw EditorFailure.invalidImage }
        var geometry = EditRecipe(); geometry.rotation = recipe.rotation; geometry.crop = recipe.crop
        let engine = self.engine
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { do { continuation.resume(returning: UIImage(cgImage: try engine.render(source, recipe: geometry).0)) } catch { continuation.resume(throwing: error) } }
        }
    }
    func save() async {
        guard let data, !saving else { return }
        if recipe.hasFaceEdits && needsFaceSelection { error = EditorFailure.selectFace.localizedDescription; return }
        saving = true; notice = ""
        defer { saving = false }
        let edits = recipe, engine = self.engine
        do {
            let jpeg: Data = try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    do {
                        let full = try engine.decode(data, maxDimension: 6000)
                        let result = try engine.renderDetails(full, recipe: edits)
                        if edits.hasFaceEdits && result.selectedIndex == nil && (edits.selectedFace != nil || result.faces.count > 1) { throw EditorFailure.selectFace }
                        guard let jpeg = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.95) else { throw EditorFailure.renderFailed }
                        continuation.resume(returning: jpeg)
                    } catch { continuation.resume(throwing: error) }
                }
            }
            try await GalleryStore.saveCopy(jpeg)
            savedRecipe = edits
            notice = "Saved a new photo. Your original is unchanged."
        } catch { self.error = error.localizedDescription }
    }
}
