import AVFoundation
import PhotosUI
import SwiftUI

/// The delivery photo: from the camera or from the library.
struct PhotoButtons: View {
    let orderID: String
    let outbox: Outbox
    @Binding var error: String?

    @State private var isCameraOpen = false
    @State private var isCameraDenied = false
    @State private var picked: PhotosPickerItem?
    @Environment(\.openURL) private var openURL

    private typealias ID = AccessibilityID.Order

    var body: some View {
        Group {
            if let data = outbox.draft(for: orderID), let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 200)
                    .accessibilityLabel("Фото доставки")
                    .accessibilityIdentifier(ID.photoDraft)
            }
            if isCameraDenied {
                Text("Нет доступа к камере. Разрешите его в Настройках или выберите фото из галереи")
                    .accessibilityIdentifier(ID.cameraDenied)
                Button("Открыть Настройки") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .accessibilityIdentifier(ID.openSettings)
            }
            if Camera.isAvailable {
                Button("Снять фото", systemImage: "camera") { Task { await openCamera() } }
                    .accessibilityIdentifier(ID.camera)
                    .fullScreenCover(isPresented: $isCameraOpen) {
                        CameraView { save($0) }.ignoresSafeArea()
                    }
            }
            PhotosPicker(selection: $picked, matching: .images) {
                Label("Выбрать из галереи", systemImage: "photo")
            }
            .accessibilityIdentifier(ID.library)
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                    error = "Не удалось открыть это фото"
                    return
                }
                save(image)
            }
        }
    }

    private func openCamera() async {
        if let fake = Camera.fakePhoto { return save(fake) }
        isCameraDenied = await !AVCaptureDevice.requestAccess(for: .video)
        isCameraOpen = !isCameraDenied
    }

    private func save(_ image: UIImage) {
        guard let jpeg = image.deliveryJPEG else {
            error = "Не удалось обработать фото"
            return
        }
        do {
            try outbox.addPhoto(jpeg, to: orderID)
            error = nil
        } catch {
            self.error = "Не удалось сохранить фото на телефоне. Проверьте свободное место"
        }
    }
}

@MainActor
private enum Camera {
    static var isAvailable: Bool {
        fakePhoto != nil || UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    /// The simulator has no camera. With `-fakeCamera YES` the button gives a drawn picture.
    static var fakePhoto: UIImage? {
        #if targetEnvironment(simulator)
        guard UserDefaults.standard.bool(forKey: "fakeCamera") else { return nil }
        return UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
            UIColor.brown.setFill()
            context.fill(CGRect(x: 250, y: 200, width: 300, height: 250))
        }
        #else
        return nil
        #endif
    }
}

private extension UIImage {
    /// Small enough for the 5 MB limit. Drawing it again also removes the place and time stored in the file.
    var deliveryJPEG: Data? {
        let scale = min(1, 1600 / max(size.width, size.height, 1))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        guard target.width >= 1, target.height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).jpegData(withCompressionQuality: 0.8) { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

private struct CameraView: UIViewControllerRepresentable {
    let onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPhoto: onPhoto, close: { dismiss() }) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onPhoto: (UIImage) -> Void
        private let close: () -> Void

        init(onPhoto: @escaping (UIImage) -> Void, close: @escaping () -> Void) {
            self.onPhoto = onPhoto
            self.close = close
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage { onPhoto(image) }
            close()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { close() }
    }
}
