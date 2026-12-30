// First run: scan the QR code in Jarvis → Settings → iPhone on the Mac, or type the address and code.
@preconcurrency import AVFoundation
import SwiftUI

struct PairView: View {
    @Environment(AppModel.self) private var app
    @State private var manual = false
    @State private var host = ""
    @State private var code = ""
    @State private var checking = false
    @State private var error: String?
    @State private var cameraDenied = false
    private let hasCamera = AVCaptureDevice.default(for: .video) != nil

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(spacing: 22) {
                    JarvisRing(size: 44).padding(.top, 40)
                    VStack(spacing: 8) {
                        Text("Pair with your Mac").font(.largeTitle.bold())
                        Text("On the Mac, open \(Brand.name) → Settings → iPhone, turn on “Answer my iPhone directly”, and scan the code.")
                            .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)

                    if !manual {
                        ZStack {
                            if cameraDenied || !hasCamera {
                                VStack(spacing: 10) {
                                    Image(systemName: "camera.fill").font(.largeTitle)
                                    Text(hasCamera ? "Camera access is off. Allow it in Settings, or enter the code by hand."
                                                   : "No camera here. Enter the address and code instead.")
                                        .font(.callout).multilineTextAlignment(.center)
                                }
                                .foregroundStyle(.white.opacity(0.75))
                                .padding()
                            } else {
                                QRScanner { found in
                                    if let p = Pairing(link: found) { Task { await tryPair(p) } }
                                    else { error = "That's not a \(Brand.name) pairing code." }
                                }
                                RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.9), lineWidth: 3).padding(40)
                            }
                        }
                        .frame(height: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .padding(.horizontal)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            CardLabel(text: "Mac address")
                            TextField("My-Mac.local or 100.x.y.z", text: $host)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                            CardLabel(text: "Access code")
                            SecureField("From \(Brand.name) → Settings → iPhone", text: $code)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                            Button {
                                Task { await pairByHand(host: host, code: code.trimmingCharacters(in: .whitespaces)) }
                            } label: {
                                Text(checking ? "Checking…" : "Pair").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent).tint(Jv.ink).foregroundStyle(.white)
                            .disabled(host.isEmpty || code.isEmpty || checking)
                        }
                        .textFieldStyle(.roundedBorder)
                        .padding(20)
                        .card()
                        .padding(.horizontal)
                    }

                    if checking && !manual { ProgressView("Reaching your Mac…") }
                    if let error { ErrorBanner(text: error).padding(.horizontal) }

                    Button(manual ? "Scan the code instead" : "Enter the address and code instead") {
                        manual.toggle()
                        error = nil
                    }
                    .foregroundStyle(Jv.ink)

                    Text("Away from home? Install Tailscale on the Mac and the iPhone, and use the Mac's Tailscale address (100.x.y.z).")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 30)
                }
                .padding(.bottom, 40)
            }
        }
        .task {
            guard hasCamera else { manual = true; return }   // no camera (e.g. the simulator): go straight to typing
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .notDetermined: cameraDenied = !(await AVCaptureDevice.requestAccess(for: .video))
            case .authorized: cameraDenied = false
            default: cameraDenied = true
            }
        }
    }

    /// Checks the Mac answers with this code before saving it.
    /// Typed in: no fingerprint to pin, so it tries the encrypted port and remembers the certificate it sees
    /// (trust on first use; scanning the code is safer). An older Mac without that port gets the plain one.
    private func pairByHand(host: String, code: String) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        let secure = Pairing(host: host, port: Pairing.defaultPort, token: code, tlsPort: Pairing.defaultTLSPort)
        let client = JarvisClient(pairing: secure)
        do {
            _ = try await client.status()
            var p = secure
            p.fingerprint = client.seenFingerprint
            error = nil
            app.pair(p)
            return
        } catch JarvisError.unreachable {
            // An older Mac: no encrypted port. Fall through to the plain one.
        } catch {
            Haptics.warning()
            self.error = error.localizedDescription
            return
        }
        checking = false
        await tryPair(Pairing(host: host, port: Pairing.defaultPort, token: code))
    }

    private func tryPair(_ p: Pairing) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            _ = try await JarvisClient(pairing: p).status()
            error = nil
            app.pair(p)
        } catch {
            Haptics.warning()
            self.error = error.localizedDescription
        }
    }
}

/// A camera view that reports the first QR code it sees, then pauses briefly so it doesn't fire twice.
struct QRScanner: UIViewRepresentable {
    let found: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        let session = AVCaptureSession()
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return view }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return view }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(context.coordinator, queue: .main)
        output.metadataObjectTypes = [.qr]
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        context.coordinator.session = session
        // AVCaptureSession is thread-safe for start/stop; Apple recommends calling them off the main thread.
        nonisolated(unsafe) let running = session
        DispatchQueue.global(qos: .userInitiated).async { running.startRunning() }
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    static func dismantleUIView(_ uiView: PreviewView, coordinator: Coordinator) {
        let s = coordinator.session
        nonisolated(unsafe) let stopping = s
        DispatchQueue.global(qos: .userInitiated).async { stopping?.stopRunning() }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let found: (String) -> Void
        var session: AVCaptureSession?
        private var last = Date.distantPast

        init(found: @escaping (String) -> Void) { self.found = found }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard Date().timeIntervalSince(last) > 2,
                  let code = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            last = Date()
            found(code)
        }
    }
}
