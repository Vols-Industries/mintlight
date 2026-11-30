import SwiftUI

enum BodyMode: String, CaseIterable { case reshape = "Reshape", legs = "Long legs" }
struct BodySelection: Identifiable { let id = UUID(); let image: UIImage; let mode: BodyMode }

struct BodyAdjustView: View {
    let image: UIImage
    let initial: EditRecipe
    let apply: (BodyReshape, LegStretch) -> Void
    @StateObject private var model = EditorModel()
    @State private var mode: BodyMode
    @State private var guides = true
    @State private var compare = false
    @State private var showError = false
    @Environment(\.dismiss) private var dismiss
    init(image: UIImage, initial: EditRecipe, mode: BodyMode, apply: @escaping (BodyReshape,LegStretch) -> Void) {
        self.image = image; self.initial = initial; self.apply = apply; _mode = State(initialValue: mode)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Toggle("Guides", isOn: $guides).toggleStyle(.button).font(.subheadline)
                    Spacer()
                    Button(compare ? "Original" : "Compare") { compare.toggle() }.font(.subheadline)
                }.padding(.horizontal, 20)
                GeometryReader { proxy in
                    let photo = compare ? image : (model.preview ?? image)
                    let size = fitted(photo.size, in: proxy.size)
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: photo).resizable().frame(width: size.width, height: size.height)
                        if guides && !compare {
                            if mode == .legs { legGuides(size) }
                            else { reshapeGuide(size) }
                        }
                    }.frame(width: size.width, height: size.height).coordinateSpace(name: "body-photo").frame(maxWidth: .infinity, maxHeight: .infinity)
                    if model.rendering { ProgressView().padding(12).background(.ultraThinMaterial, in: Capsule()).padding(12).allowsHitTesting(false) }
                }.clipped()
                VStack(spacing: 12) {
                    Picker("Body adjustment", selection: $mode) { ForEach(BodyMode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    if mode == .reshape {
                        Text("Drag the oval onto your waist, hips, or another area.").font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Waist") { preset(y: 0.5, rx: 0.25, ry: 0.14) }
                            Button("Hips") { preset(y: 0.62, rx: 0.3, ry: 0.18) }
                            Spacer()
                            Text("Area").font(.caption).foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("Width").font(.caption).frame(width: 42, alignment: .leading)
                            Slider(value: binding(\.body.radiusX), in: 0.08...0.55).accessibilityLabel("Reshape area width")
                            Text("Height").font(.caption)
                            Slider(value: binding(\.body.radiusY), in: 0.08...0.45).accessibilityLabel("Reshape area height")
                        }
                        HStack {
                            Text("Wider").font(.caption)
                            Slider(value: binding(\.body.amount), in: -0.5...0.8).accessibilityLabel("Body reshape strength")
                            Text("Slimmer").font(.caption)
                        }
                    } else {
                        Text("Drag the lines to the top and bottom of the legs.").font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Text("Length").font(.caption)
                            Slider(value: binding(\.legs.amount), in: 0...0.35).accessibilityLabel("Leg length")
                            Text("+\(Int(model.recipe.legs.amount*100))%").font(.caption.monospacedDigit()).frame(width: 42)
                        }
                    }
                    HStack {
                        Button("Reset \(mode == .legs ? "length" : "reshape")") {
                            if mode == .legs { model.recipe.legs = LegStretch() } else { model.recipe.body = BodyReshape() }; model.schedule()
                        }.font(.subheadline)
                        Spacer()
                    }
                    Text("Nearby background can move with the selected area.").font(.caption2).foregroundStyle(.secondary)
                }.padding(18).background(Color(white: 0.07))
            }.background(.black).navigationTitle("Body").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Apply") { apply(model.recipe.body, model.recipe.legs); dismiss() }.disabled(model.preview == nil || model.rendering) }
                }
        }.preferredColorScheme(.dark).tint(lumenTint)
            .task {
                var recipe = initial; recipe.rotation = 0; recipe.crop = .full; recipe.points = []
                model.recipe = recipe
                if let data = image.pngData() { model.load(data) }
            }
            .onChange(of: model.error) { _, value in showError = value != nil }
            .alert("Couldn’t preview this adjustment", isPresented: $showError) { Button("OK") { model.error = nil } } message: { Text(model.error ?? "") }
    }
    private func binding(_ path: WritableKeyPath<EditRecipe,Double>) -> Binding<Double> {
        Binding(get: { model.recipe[keyPath: path] }, set: { model.recipe[keyPath: path] = $0; model.schedule() })
    }
    private func preset(y: Double, rx: Double, ry: Double) {
        model.recipe.body.x = 0.5; model.recipe.body.y = y; model.recipe.body.radiusX = rx; model.recipe.body.radiusY = ry; model.schedule()
    }
    private func reshapeGuide(_ size: CGSize) -> some View {
        let shape = model.recipe.body, legs = model.recipe.legs
        let top = legs.displayY(shape.y-shape.radiusY), bottom = legs.displayY(shape.y+shape.radiusY)
        return Ellipse().stroke(lumenTint, style: StrokeStyle(lineWidth: 1.5, dash: [6,4]))
            .background(lumenTint.opacity(0.05), in: Ellipse())
            .frame(width: shape.radiusX*size.width*2, height: (bottom-top)*size.height)
            .overlay { Image(systemName: "arrow.up.and.down.and.arrow.left.and.right").font(.title3).foregroundStyle(.white).padding(10).background(.black.opacity(0.4), in: Circle()) }
            .contentShape(Ellipse()).position(x: shape.x*size.width, y: (top+bottom)/2*size.height)
            .gesture(DragGesture(coordinateSpace: .named("body-photo")).onChanged { value in
                model.recipe.body.x = min(0.95,max(0.05,value.location.x/size.width))
                model.recipe.body.y = min(0.95,max(0.05,legs.sourceY(value.location.y/size.height)))
                model.schedule()
            }).accessibilityLabel("Body reshape area")
    }
    private func legGuides(_ size: CGSize) -> some View {
        let legs = model.recipe.legs
        return ZStack(alignment: .topLeading) {
            let top = legs.displayY(legs.start)*size.height, bottom = legs.displayY(legs.end)*size.height
            Rectangle().fill(lumenTint.opacity(0.08)).frame(width: size.width, height: max(0,bottom-top)).offset(y: top).allowsHitTesting(false)
            ForEach(0..<2) { index in
                HStack {
                    Text(index == 0 ? "TOP" : "BOTTOM").font(.caption2.bold()).padding(6).background(.black.opacity(0.6), in: Capsule())
                    Rectangle().fill(lumenTint).frame(height: 1.5)
                    Image(systemName: "arrow.up.and.down").font(.subheadline).padding(8).background(lumenTint, in: Circle()).foregroundStyle(.black)
                }.foregroundStyle(.white).frame(width: size.width, height: 44).contentShape(Rectangle()).position(x: size.width/2, y: index == 0 ? top : bottom)
                    .gesture(DragGesture(coordinateSpace: .named("body-photo")).onChanged { value in
                        let p = min(1,max(0,value.location.y/size.height)), a = model.recipe.legs.amount
                        if index == 0 {
                            let start = p*(1+a*model.recipe.legs.end)/(1+p*a)
                            model.recipe.legs.start = min(model.recipe.legs.end-0.08,max(0,start))
                        } else {
                            let start = model.recipe.legs.start
                            let end = (p*(1-a*start)+a*start)/(1+a-p*a)
                            model.recipe.legs.end = max(start+0.08,min(1,end))
                        }
                        model.schedule()
                    }).accessibilityLabel(index == 0 ? "Top of legs" : "Bottom of legs")
            }
        }.frame(width: size.width, height: size.height)
    }
}
