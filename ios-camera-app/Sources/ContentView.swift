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
    @State private var pinchBaseZoom: CGFloat = 1.0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            CameraPreviewView(session: streamer.session)
                .ignoresSafeArea()
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            streamer.setZoom(pinchBaseZoom * value)
                        }
                        .onEnded { _ in
                            pinchBaseZoom = streamer.zoomFactor
                        }
                )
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
                        Text(streamer.isHighQuality ? "FHD 1080p" : "HD 720p")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.18), in: Capsule())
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
                    // Zoom Quick Buttons + Slider
                    HStack(spacing: 8) {
                        ForEach([1.0, 2.0, 3.0], id: \.self) { preset in
                            if CGFloat(preset) <= streamer.maxZoomFactor + 0.01 {
                                let isActive = abs(streamer.zoomFactor - CGFloat(preset)) < 0.25
                                Button {
                                    pinchBaseZoom = CGFloat(preset)
                                    streamer.setZoom(CGFloat(preset))
                                } label: {
                                    Text("\(Int(preset))x")
                                        .font(.caption2.weight(.bold))
                                        .frame(width: 34, height: 28)
                                        .background(isActive ? Color.pink.opacity(0.85) : Color.white.opacity(0.16), in: Capsule())
                                        .foregroundStyle(.white)
                                }
                            }
                        }

                        Slider(
                            value: Binding(
                                get: { Double(streamer.zoomFactor) },
                                set: { newVal in
                                    pinchBaseZoom = CGFloat(newVal)
                                    streamer.setZoom(CGFloat(newVal))
                                }
                            ),
                            in: 1.0...Double(max(1.5, streamer.maxZoomFactor))
                        )
                        .tint(.pink)

                        Text(String(format: "%.1fx", Double(streamer.zoomFactor)))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, alignment: .trailing)
                    }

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
                            pinchBaseZoom = 1.0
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
