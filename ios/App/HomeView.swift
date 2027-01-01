import AVFoundation
import PhotosUI
import SwiftUI

struct HomeView: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.openURL) private var openURL
    @State private var model = CaptureModel()
    @State private var photo: PhotosPickerItem?
    @State private var showsCamera = false
    @State private var showsPhotos = false
    @State private var showsFiles = false
    @State private var showsSettings = false
    @State private var cameraDenied = false

    var body: some View {
        NavigationStack {
            StatusView(model: model, settings: settings.value) {
                model.retry(settings: settings.value)
            } openSettings: {
                showsSettings = true
            }
            .safeAreaBar(edge: .bottom) { actions.padding(.horizontal, 20).padding(.bottom, 8) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showsSettings = true }
                }
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sheet(item: $model.found) { found in
            ReviewView(events: found.events) { added in
                model.found = nil
                model.finish(added: added)
            }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { image in
                showsCamera = false
                if let image { read { try Capture.image(from: image) } }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showsPhotos, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            read {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw ExtractionError.unreadable
                }
                return try Capture.image(from: data)
            }
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.pdf, .image]) { result in
            read { try Capture.file(at: result.get()) }
        }
        .alert("No Camera Access", isPresented: $cameraDenied) {
            Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("Cancel", role: .cancel) {}
        }
        .sensoryFeedback(.success, trigger: model.phase) { _, phase in
            if case .added = phase { true } else { false }
        }
    }

    @ViewBuilder private var actions: some View {
        Group {
            if model.phase == .reading {
                Button("Cancel", role: .cancel) { model.cancel() }.buttonStyle(.glass)
            } else if !settings.value.hasKey {
                Button("Add Key") { showsSettings = true }.buttonStyle(.glassProminent)
            } else if !settings.value.isReady {
                Button("Choose Model") { showsSettings = true }.buttonStyle(.glassProminent)
            } else {
                VStack(spacing: 12) {
                    Button("Take Photo", systemImage: "camera") { Task { await openCamera() } }
                        .buttonStyle(.glassProminent)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { otherSources }
                        VStack(spacing: 12) { otherSources }
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .controlSize(.large)
        .buttonSizing(.flexible)
        // Leaves room for the message above at the largest text sizes.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder private var otherSources: some View {
        Button("Photos", systemImage: "photo.on.rectangle") { showsPhotos = true }
        Button("Files", systemImage: "folder") { showsFiles = true }
    }

    private func openCamera() async {
        #if targetEnvironment(simulator)
        // The simulator has no camera, so a test can pass a picture instead.
        if let path = ProcessInfo.processInfo.environment["FAKE_PHOTO"] {
            read { try Capture.file(at: URL(filePath: path)) }
        }
        #else
        if await AVCaptureDevice.requestAccess(for: .video) { showsCamera = true } else { cameraDenied = true }
        #endif
    }

    private func read(_ load: @escaping @Sendable () async throws -> Capture) {
        model.read(settings: settings.value, load: load)
    }
}
