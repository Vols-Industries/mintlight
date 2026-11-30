import SwiftUI

struct CropSelection: Identifiable { let id = UUID(); let image: UIImage }
struct CropView: View {
    let image: UIImage
    let apply: (CropRegion) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var crop = CropRegion.full
    init(image: UIImage, initialCrop: CropRegion = .full, apply: @escaping (CropRegion) -> Void) {
        self.image = image; self.apply = apply; _crop = State(initialValue: initialCrop)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                GeometryReader { proxy in
                    let size = fitted(image.size, in: proxy.size)
                    ZStack {
                        Image(uiImage: image).resizable().frame(width: size.width, height: size.height)
                        let box = CGRect(x: crop.x * size.width, y: crop.y * size.height, width: crop.width * size.width, height: crop.height * size.height)
                        Path { path in path.addRect(CGRect(origin: .zero, size: size)); path.addRect(box) }
                            .fill(.black.opacity(0.55), style: FillStyle(eoFill: true)).frame(width: size.width, height: size.height)
                        Rectangle().stroke(.white, lineWidth: 1.5).frame(width: box.width, height: box.height).position(x: box.midX, y: box.midY)
                        ForEach(0..<4) { corner in
                            let x = corner % 2 == 0 ? box.minX : box.maxX
                            let y = corner < 2 ? box.minY : box.maxY
                            Circle().fill(.white).frame(width: 16, height: 16).frame(width: 44, height: 44).contentShape(Rectangle()).position(x: x, y: y)
                                .gesture(DragGesture(coordinateSpace: .named("crop")).onChanged { value in
                                    let nx = min(1,max(0,value.location.x / size.width)), ny = min(1,max(0,value.location.y / size.height))
                                    let right = crop.x + crop.width, bottom = crop.y + crop.height
                                    if corner % 2 == 0 { let left = min(nx,right-0.08); crop.width = right-left; crop.x = left } else { crop.width = max(0.08,nx-crop.x) }
                                    if corner < 2 { let top = min(ny,bottom-0.08); crop.height = bottom-top; crop.y = top } else { crop.height = max(0.08,ny-crop.y) }
                                })
                        }
                    }.frame(width: size.width, height: size.height).coordinateSpace(name: "crop").frame(maxWidth: .infinity, maxHeight: .infinity)
                }.padding(22)
                Text("Drag the corners to frame your photo.").font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 24) {
                    Button("Reset") { crop = .full }
                    Button("Square") { setRatio(1) }
                    Button("4:3") { setRatio(4.0/3) }
                    Button("16:9") { setRatio(16.0/9) }
                }.padding(.bottom, 30)
            }.background(.black).foregroundStyle(.white)
                .navigationTitle("Crop").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Apply") { apply(crop); dismiss() }.disabled(!crop.valid) }
                }
        }.preferredColorScheme(.dark)
    }
    private func setRatio(_ ratio: Double) {
        let native = image.size.width / image.size.height
        if native > ratio { let w = ratio / native; crop = CropRegion(x: (1-w)/2, y: 0, width: w, height: 1) }
        else { let h = native/ratio; crop = CropRegion(x: 0, y: (1-h)/2, width: 1, height: h) }
    }
}
func fitted(_ image: CGSize, in container: CGSize) -> CGSize {
    guard image.width > 0, image.height > 0 else { return .zero }
    let scale = min(container.width/image.width, container.height/image.height)
    return CGSize(width: image.width*scale, height: image.height*scale)
}
