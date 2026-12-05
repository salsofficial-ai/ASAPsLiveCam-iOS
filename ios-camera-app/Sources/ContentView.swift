import AVFoundation
import SwiftUI

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        if let conn = view.videoPreviewLayer.connection, conn.isVideoOrientationSupported {
            conn.videoOrientation = .portrait
        }
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        if let conn = uiView.videoPreviewLayer.connection, conn.isVideoOrientationSupported {
            conn.videoOrientation = .portrait
        }
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}

struct ContentView: View {
    @StateObject private var streamer = CameraStreamer()
    @AppStorage("pcHostIp") private var pcHostIp = "192.168.1.100:8765"
    @FocusState private var ipFieldFocused: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            CameraPreviewView(session: streamer.session)
                .ignoresSafeArea()
                .onTapGesture {
                    ipFieldFocused = false
                }

            VStack {
                // Top Liquid Glass Status Pill
                HStack(spacing: 10) {
                    Circle()
                        .fill(streamer.isStreaming ? Color.green : Color.white.opacity(0.45))
                        .frame(width: 9, height: 9)

                    Text(streamer.statusMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Spacer()

                    Button {
                        streamer.toggleQuality()
                    } label: {
                        Text(streamer.isHighQuality ? "HD 720p" : "SD 480p")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.16), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()

                // Bottom Liquid Glass Control Card
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "desktopcomputer")
                            .foregroundStyle(.pink)
                        TextField("IP คอม เช่น 192.168.1.10:8765", text: $pcHostIp)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .foregroundStyle(.white)
                            .font(.subheadline.monospaced())
                            .focused($ipFieldFocused)
                            .disabled(streamer.isStreaming)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    HStack(spacing: 10) {
                        Button {
                            ipFieldFocused = false
                            if streamer.isStreaming {
                                streamer.stopStreaming()
                            } else {
                                streamer.startStreaming(hostAndPort: pcHostIp)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: streamer.isStreaming ? "stop.circle.fill" : "video.fill")
                                Text(streamer.isStreaming ? "หยุดส่งภาพ" : "เชื่อมต่อคอม (Live)")
                                    .fontWeight(.bold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                LinearGradient(
                                    colors: streamer.isStreaming
                                        ? [Color.red.opacity(0.9), Color.pink.opacity(0.9)]
                                        : [Color.pink, Color.cyan],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                            .foregroundStyle(.white)
                        }

                        Button {
                            streamer.switchCamera()
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                                .font(.title3)
                                .frame(width: 48, height: 48)
                                .background(.white.opacity(0.16), in: Circle())
                                .foregroundStyle(.white)
                        }

                        if !streamer.isFrontCamera {
                            Button {
                                streamer.toggleTorch()
                            } label: {
                                Image(systemName: streamer.isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                    .font(.title3)
                                    .frame(width: 48, height: 48)
                                    .background(streamer.isTorchOn ? Color.yellow.opacity(0.35) : Color.white.opacity(0.16), in: Circle())
                                    .foregroundStyle(streamer.isTorchOn ? .yellow : .white)
                            }
                        }
                    }
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
        .onAppear {
            streamer.requestPermissionAndStart()
        }
    }
}
