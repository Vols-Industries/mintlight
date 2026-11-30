import SwiftUI
import PhotosUI

let mintTint = Color(red: 0.65, green: 0.94, blue: 0.77)

@main struct MintlightApp: App {
    var body: some Scene {
        WindowGroup {
            GalleryHome().tint(mintTint).preferredColorScheme(.dark)
        }
    }
}

/// The public pages the App Store listing also links to.
enum AppLinks {
    static let privacy = URL(string: "https://vols-industries.github.io/light-apps/mintlight/privacy.html")!
    static let support = URL(string: "https://vols-industries.github.io/light-apps/support.html#mintlight")!
}

struct EditingPhoto: Identifiable { let id = UUID(); let data: Data }

struct GalleryHome: View {
    @StateObject private var library = GalleryStore()
    @State private var selection: PhotosPickerItem?
    @State private var editing: EditingPhoto?
    @State private var loading = false
    @State private var showError = false
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Your light.\nYour perspective.").font(.system(size: 32, weight: .semibold, design: .rounded))
                            Text("Beauty, light, and a personal touch.").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "camera.aperture").font(.system(size: 38, weight: .thin)).foregroundStyle(mintTint)
                    }.padding(.top, 12)

                    PhotosPicker(selection: $selection, matching: .images, photoLibrary: .shared()) {
                        Label("Choose a photo", systemImage: "plus").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
                    }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(loading)

                    if library.authorization == .authorized || library.authorization == .limited {
                        HStack {
                            Text(library.authorization == .limited ? "Selected photos" : "Your photos").font(.title3.bold())
                            Spacer()
                            Text("\(library.assets.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if library.assets.isEmpty {
                            ContentUnavailableView("No photos yet", systemImage: "photo.on.rectangle", description: Text("Choose a photo above to start editing."))
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 3)], spacing: 3) {
                            ForEach(library.assets, id: \.localIdentifier) { asset in
                                Button {
                                    loading = true
                                    Task {
                                        defer { loading = false }
                                        do { editing = EditingPhoto(data: try await GalleryStore.data(for: asset)) }
                                        catch { library.error = error.localizedDescription }
                                    }
                                } label: { PhotoTile(asset: asset).clipShape(RoundedRectangle(cornerRadius: 5)) }
                                .accessibilityLabel("Edit photo from \(asset.creationDate?.formatted(date: .abbreviated, time: .omitted) ?? "your library")")
                                .disabled(loading)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            Label("Make it yours", systemImage: "slider.horizontal.3").font(.title3.bold())
                            Text("Smooth skin, tune your glow, remove blemishes, and adjust proportions. Finish with your favorite light and color.").foregroundStyle(.secondary)
                            Divider()
                            Button("Browse my photo library") {
                                if library.authorization == .denied || library.authorization == .restricted {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                                } else { Task { await library.connect() } }
                            }.font(.headline)
                            Text("Or choose just one photo above.").font(.footnote).foregroundStyle(.secondary)
                        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22))
                    }
                    Label("Edits stay on your iPhone. Originals stay safe.", systemImage: "lock.shield").font(.footnote).foregroundStyle(.secondary)
                    HStack(spacing: 18) {
                        Link("Privacy policy", destination: AppLinks.privacy)
                        Link("Support", destination: AppLinks.support)
                    }.font(.footnote)
                }.padding(20)
            }.background(Color(white: 0.035))
                .navigationTitle("Mintlight").navigationBarTitleDisplayMode(.inline)
                .overlay { if loading { ProgressView("Opening photo…").padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)) } }
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            loading = true
            Task {
                defer { loading = false; selection = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw EditorFailure.invalidImage }
                    editing = EditingPhoto(data: data)
                } catch { library.error = error.localizedDescription }
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { library.reload() } }
        .fullScreenCover(item: $editing) { photo in EditorScreen(data: photo.data) }
        .onChange(of: library.error) { _, value in showError = value != nil }
        .alert("Couldn’t open photo", isPresented: $showError) {
            Button("OK") { library.error = nil }
        } message: { Text(library.error ?? "") }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--demo-editor") { editing = EditingPhoto(data: DemoPhoto.data()) }
            if ProcessInfo.processInfo.arguments.contains("--demo-faces"),
               let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("test-group.png"),
               let data = try? Data(contentsOf: url) { editing = EditingPhoto(data: data) }
            #endif
        }
    }
}

#if DEBUG
// A deterministic fixture for UI checks. It never reads or writes the user's library.
enum DemoPhoto {
    static func data() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1200))
        return renderer.pngData { output in
            let ctx = output.cgContext
            let colors = [UIColor(red: 0.12, green: 0.3, blue: 0.4, alpha: 1).cgColor, UIColor(red: 0.9, green: 0.6, blue: 0.43, alpha: 1).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0,1])!
            ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 900, y: 1200), options: [])
            ctx.setFillColor(UIColor(red: 1, green: 0.87, blue: 0.6, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: 575, y: 160, width: 160, height: 160))
            for (index, color) in [UIColor(red: 0.15, green: 0.38, blue: 0.38, alpha: 1), UIColor(red: 0.08, green: 0.25, blue: 0.28, alpha: 1)].enumerated() {
                ctx.setFillColor(color.cgColor); ctx.move(to: CGPoint(x: 0, y: 650 + index * 250))
                ctx.addCurve(to: CGPoint(x: 900, y: 650 + index * 120), control1: CGPoint(x: 300, y: 350 + index * 300), control2: CGPoint(x: 650, y: 1000))
                ctx.addLine(to: CGPoint(x: 900, y: 1200)); ctx.addLine(to: CGPoint(x: 0, y: 1200)); ctx.closePath(); ctx.fillPath()
            }
        }
    }
}
#endif
