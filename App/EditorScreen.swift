import SwiftUI

private enum EditorTool: String, CaseIterable {
    case face = "Beauty", repair = "Repair", body = "Body", shape = "Shape", light = "Light", filters = "Filters"
    var icon: String {
        switch self { case .shape: return "crop.rotate"; case .filters: return "camera.filters"; case .light: return "sun.max"; case .face: return "face.smiling"; case .repair: return "bandage"; case .body: return "figure.stand" }
    }
}

struct EditorScreen: View {
    let data: Data
    @StateObject private var model = EditorModel()
    @Environment(\.dismiss) private var dismiss
    @State private var tool = EditorTool.face
    @State private var repairKind = RetouchPoint.Kind.blemish
    @State private var radius = 0.025
    @State private var compare = false
    @State private var cropSelection: CropSelection?
    @State private var bodySelection: BodySelection?
    @State private var confirmClose = false
    @State private var confirmReset = false
    @State private var lightAdjustment = "Exposure"
    @State private var faceAdjustment = "Beauty"
    @State private var faceSection = "Skin"
    @State private var featureAdjustment = "Eyes"
    @State private var showError = false
    @State private var showSaved = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 40) }.disabled(model.history.undo.isEmpty).accessibilityLabel("Undo")
                    Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 44, height: 40) }.disabled(model.history.redo.isEmpty).accessibilityLabel("Redo")
                    Spacer()
                    Button { compare.toggle() } label: { Label(compare ? "Original" : "Compare", systemImage: "square.on.square").font(.subheadline.weight(.medium)).padding(.horizontal, 12).frame(height: 40).background(compare ? lumenTint.opacity(0.17) : .clear, in: Capsule()) }.accessibilityLabel("Compare original")
                    Button { confirmReset = true } label: { Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 40) }.disabled(model.recipe == EditRecipe()).accessibilityLabel("Reset edits")
                }.padding(.horizontal, 10).disabled(model.saving)

                ZStack {
                    Color.black
                    if let image = compare ? model.original : model.preview {
                        PhotoCanvas(image: image, canRetouch: tool == .repair && !compare && !model.rendering && !model.saving, radius: radius,
                                    faces: tool == .face && !compare && (model.faces.count > 1 || model.needsFaceSelection) ? model.faces : [],
                                    selectedFaceIndex: model.selectedFaceIndex,
                                    selectFace: { if !model.saving { model.selectFace($0) } }) { point in
                            model.change { $0.points.append(RetouchPoint(x: point.x, y: point.y, radius: radius, kind: repairKind)) }
                        }
                    } else { ProgressView("Opening photo…") }
                    if model.rendering && model.preview != nil { VStack { HStack { Spacer(); ProgressView().padding(10).background(.ultraThinMaterial, in: Capsule()) }; Spacer() }.padding(12).allowsHitTesting(false) }
                    if compare { VStack { Spacer(); Text("ORIGINAL").font(.caption.bold()).padding(8).background(.black.opacity(0.6), in: Capsule()) }.padding(12).allowsHitTesting(false) }
                }.frame(maxHeight: .infinity).clipped()

                VStack(spacing: 12) {
                    Text(hint).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity).frame(minHeight: 28)
                    controls.frame(minHeight: 100)
                    HStack(spacing: 0) {
                        ForEach(EditorTool.allCases, id: \.self) { item in
                            Button { tool = item; compare = false } label: {
                                VStack(spacing: 6) { Image(systemName: item.icon).font(.system(size: 21)); Text(item.rawValue).font(.caption.weight(.medium)) }
                                    .frame(maxWidth: .infinity).frame(height: 60)
                                    .foregroundStyle(tool == item ? lumenTint : .secondary)
                                    .background(tool == item ? lumenTint.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 12))
                            }.accessibilityIdentifier("tool-\(item.rawValue)")
                        }
                    }
                }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6).background(Color(white: 0.07))
                    .disabled(model.preview == nil || model.saving || compare)
            }.background(.black)
                .navigationTitle("Edit photo").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { if model.hasUnsavedEdits { confirmClose = true } else { dismiss() } }.disabled(model.saving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button { Task { await model.save() } } label: {
                            if model.saving { ProgressView() } else { Text("Save copy").fontWeight(.semibold) }
                        }.disabled(model.preview == nil || model.saving || model.rendering || (model.recipe.hasFaceEdits && model.needsFaceSelection)).accessibilityIdentifier("save-copy")
                    }
                }
        }.tint(lumenTint).preferredColorScheme(.dark).interactiveDismissDisabled()
            .task { model.load(data) }
            .sheet(item: $cropSelection) { selection in
                CropView(image: selection.image, initialCrop: model.recipe.crop) { region in model.change { $0.crop = region; $0.points = []; $0.body = BodyReshape(); $0.legs = LegStretch() } }
            }
            .sheet(item: $bodySelection) { selection in
                BodyAdjustView(image: selection.image, initial: model.recipe, mode: selection.mode) { body, legs in
                    model.change { $0.body = body; $0.legs = legs; $0.points = [] }
                }
            }
            .confirmationDialog("Discard unsaved edits?", isPresented: $confirmClose, titleVisibility: .visible) {
                Button("Discard edits", role: .destructive) { dismiss() }; Button("Keep editing", role: .cancel) {}
            }
            .confirmationDialog("Reset all edits?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { model.change { $0 = EditRecipe() }; compare = false }
            }
            .onChange(of: model.error) { _, value in showError = value != nil }
            .onChange(of: model.notice) { _, value in showSaved = !value.isEmpty }
            .alert("Couldn’t complete that edit", isPresented: $showError) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "") }
            .alert("Saved to Photos", isPresented: $showSaved) {
                Button("Keep editing") { model.notice = "" }
                Button("Done") { model.notice = ""; dismiss() }
            } message: { Text(model.notice) }
    }
    private var hint: String {
        if compare { return "Tap Original to return to your edit." }
        switch tool {
        case .shape: return "Crop and rotate first; changing them resets body and spot edits."
        case .filters: return "Choose a look. Your lighting adjustments stay applied."
        case .light: return "Fine-tune the light and color."
        case .face:
            if model.faceCount == nil { return "Finding faces…" }
            if model.needsFaceSelection { return "\(model.faces.count) faces found. Tap a circle to choose." }
            if model.faces.count > 1, let index = model.selectedFaceIndex { return "Face \(index+1) selected. Tap another circle to switch." }
            if model.faceCount == 0 && !model.rendering { return "No face detected. Try a clearer, front-facing portrait." }
            return faceSection == "Skin" ? "Skin edits apply to this face; eyes and lips stay defined." : "Adjust this face’s features. Use Compare to check the result."
        case .body: return "Choose an area and adjust its proportions. Spot edits reset."
        case .repair: return repairKind == .blemish ? "Pinch to zoom, then tap a small blemish. Undo to retry." : "Zoom in, use a small brush, then tap each red pupil."
        }
    }
    @ViewBuilder private var controls: some View {
        switch tool {
        case .shape:
            HStack(spacing: 30) {
                Button {
                    Task { do { cropSelection = CropSelection(image: try await model.cropSource()) } catch { model.error = error.localizedDescription } }
                } label: { Label("Crop", systemImage: "crop").padding(16).background(.white.opacity(0.07), in: Capsule()) }
                Button { model.change { $0.rotation += 1; $0.crop = .full; $0.points = []; $0.body = BodyReshape(); $0.legs = LegStretch() } } label: { Label("Rotate", systemImage: "rotate.right").padding(16).background(.white.opacity(0.07), in: Capsule()) }
            }
        case .filters:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(EditRecipe.filters, id: \.self) { name in
                        Button { model.change { $0.filter = name } } label: {
                            VStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 14).fill(filterColor(name).gradient).frame(width: 58, height: 48).overlay { if model.recipe.filter == name { Image(systemName: "checkmark").font(.headline).foregroundStyle(.white) } }
                                Text(name).font(.caption).foregroundStyle(model.recipe.filter == name ? lumenTint : .white)
                            }
                        }.accessibilityIdentifier("filter-\(name)")
                    }
                }
            }
        case .light:
            VStack(spacing: 12) {
                choiceRow(["Exposure", "Brightness", "Contrast", "Saturation", "Warmth", "Shadows", "Highlights"], selected: $lightAdjustment)
                switch lightAdjustment {
                case "Brightness": adjustment(\.brightness, range: -0.25...0.25, title: "Brightness")
                case "Contrast": adjustment(\.contrast, range: 0.6...1.5, title: "Contrast")
                case "Saturation": adjustment(\.saturation, range: 0...2, title: "Saturation")
                case "Warmth": adjustment(\.warmth, range: -1...1, title: "Warmth")
                case "Shadows": adjustment(\.shadows, range: 0...1, title: "Shadows")
                case "Highlights": adjustment(\.highlights, range: 0...1, title: "Highlights")
                default: adjustment(\.exposure, range: -2...2, title: "Exposure")
                }
            }
        case .face:
            VStack(spacing: 10) {
                Picker("Face controls", selection: $faceSection) {
                    Text("Skin").tag("Skin")
                    Text("Features").tag("Features")
                }.pickerStyle(.segmented)
                if faceSection == "Skin" {
                  HStack(spacing: 20) {
                    Button("Natural") { model.change { $0.wrinkles = 0.15; $0.skinTone = 0; $0.beauty = 0.35; $0.smoothness = 0; $0.glow = 0.05 } }
                    Button("Soft") { model.change { $0.wrinkles = 0.45; $0.skinTone = 0; $0.beauty = 0.7; $0.smoothness = 0.2; $0.glow = 0.12 } }
                    Button("Radiant") { model.change { $0.wrinkles = 0.25; $0.skinTone = 0; $0.beauty = 0.5; $0.smoothness = 0; $0.glow = 0.5 } }
                    Spacer()
                  }.font(.caption.weight(.semibold))
                  choiceRow(["Beauty", "Wrinkles", "Smooth", "Skin tone", "Glow"], selected: $faceAdjustment)
                  switch faceAdjustment {
                case "Wrinkles": adjustment(\.wrinkles, range: 0...1, title: "Wrinkle softening")
                case "Smooth": adjustment(\.smoothness, range: 0...1, title: "Skin smoothing")
                case "Skin tone": adjustment(\.skinTone, range: -1...1, title: "Skin tone")
                case "Glow": adjustment(\.glow, range: 0...1, title: "Skin glow")
                default: adjustment(\.beauty, range: 0...1, title: "Beauty strength")
                  }
                } else {
                    choiceRow(["Eyes", "Nose size", "Nose width", "Lips"], selected: $featureAdjustment)
                    switch featureAdjustment {
                    case "Nose size": adjustment(\.noseSize, range: -1...1, title: "Nose size")
                    case "Nose width": adjustment(\.noseWidth, range: -1...1, title: "Nose width")
                    case "Lips": adjustment(\.lipFullness, range: 0...1, title: "Lip fullness")
                    default: adjustment(\.eyeSize, range: -1...1, title: "Eye size")
                    }
                }
            }.disabled(model.faceCount == nil || model.needsFaceSelection)
        case .body:
            HStack(spacing: 20) {
                ForEach(BodyMode.allCases, id: \.self) { mode in
                    Button {
                        Task { do { bodySelection = BodySelection(image: try await model.bodySource(), mode: mode) } catch { model.error = error.localizedDescription } }
                    } label: { Label(mode.rawValue, systemImage: mode == .legs ? "arrow.up.and.down" : "arrow.left.and.right").padding(16).background(.white.opacity(0.07), in: Capsule()) }
                }
            }
        case .repair:
            VStack(spacing: 10) {
                Picker("Repair tool", selection: $repairKind) {
                    Text("Spot fixer").tag(RetouchPoint.Kind.blemish)
                    Text("Red-eye").tag(RetouchPoint.Kind.redEye)
                }.pickerStyle(.segmented)
                HStack { Text("Brush").font(.caption); Slider(value: $radius, in: 0.005...0.065).accessibilityLabel("Brush size"); Text("\(Int(radius*1000))").font(.caption.monospacedDigit()).frame(width: 26) }
            }
        }
    }
    private func adjustment(_ key: WritableKeyPath<EditRecipe, Double>, range: ClosedRange<Double>, title: String) -> some View {
        HStack(spacing: 12) {
            Slider(value: Binding(get: { model.recipe[keyPath: key] }, set: { model.recipe[keyPath: key] = $0; model.schedule() }), in: range, onEditingChanged: model.sliderEditing).accessibilityLabel(title)
            Text(model.recipe[keyPath: key], format: .number.precision(.fractionLength(2))).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 38)
        }
    }
    private func choiceRow(_ values: [String], selected: Binding<String>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(values, id: \.self) { value in
                    Button { selected.wrappedValue = value } label: { Text(value).font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8).background(selected.wrappedValue == value ? lumenTint.opacity(0.16) : .white.opacity(0.04), in: Capsule()).foregroundStyle(selected.wrappedValue == value ? lumenTint : .secondary) }
                }
            }
        }
    }
    private func filterColor(_ name: String) -> Color {
        switch name { case "Vivid": return .pink; case "Warm": return .orange; case "Cool": return .cyan; case "Mono": return .gray; case "Noir": return Color(white: 0.2); case "Fade": return .brown; case "Chrome": return .purple; default: return .teal }
    }
}
