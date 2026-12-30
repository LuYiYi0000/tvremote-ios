import SwiftUI

struct RootView: View {
    @StateObject private var store = TVStore()
    @State private var showLogs = false

    var body: some View {
        ZStack {
            Background()
            Group {
                switch store.stage {
                case .setup:
                    SetupView(store: store)
                case .remote:
                    RemoteView(store: store)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: store.stage)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showLogs) {
            LogView(store: store)
        }
        .sheet(isPresented: $store.codePrompt) {
            PairCodeView(store: store)
        }
        .overlay(alignment: .topTrailing) {
            Button {
                showLogs = true
            } label: {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(.trailing, 16)
            .padding(.top, 6)
            .tint(.white.opacity(0.8))
        }
    }
}

struct Background: View {
    @State private var breathe = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Circle()
                .fill(RadialGradient(colors: [Color.blue.opacity(0.45), .clear],
                                     center: .center, startRadius: 4, endRadius: 300))
                .frame(width: 560, height: 560)
                .offset(x: -130, y: -280)
                .blur(radius: 60)
                .scaleEffect(breathe ? 1.1 : 0.9)
            Circle()
                .fill(RadialGradient(colors: [Color.purple.opacity(0.4), .clear],
                                     center: .center, startRadius: 4, endRadius: 280))
                .frame(width: 520, height: 520)
                .offset(x: 140, y: 300)
                .blur(radius: 70)
                .scaleEffect(breathe ? 0.92 : 1.08)
        }
        .animation(.easeInOut(duration: 6).repeatForever(autoreverses: true), value: breathe)
        .onAppear { breathe = true }
        .ignoresSafeArea()
    }
}

// MARK: - 设置页

struct SetupView: View {
    @ObservedObject var store: TVStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("电视遥控器")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                    Text("局域网直连，走 Google TV 官方遥控协议")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.45))
                }
                .padding(.top, 40)

                VStack(alignment: .leading, spacing: 10) {
                    Text("电视 IP")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.5))
                    TextField("192.168.1.10", text: $store.host)
                        .keyboardType(.decimalPad)
                        .textInputAutocapitalization(.never)
                        .padding(14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }

                HStack(spacing: 12) {
                    Button {
                        store.startScan()
                    } label: {
                        Label(store.scanning ? "扫描中" : "扫描局域网", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(store.scanning)

                    Button {
                        if store.paired {
                            store.connectRemote()
                        } else {
                            store.startPairing()
                        }
                    } label: {
                        Text(store.paired ? "连接" : "配对")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                    }
                }
                .tint(.white)

                if !store.scanText.isEmpty {
                    Text(store.scanText)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.45))
                }

                if !store.foundHosts.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(store.foundHosts, id: \.self) { address in
                            Button {
                                store.host = address
                                store.startPairing()
                            } label: {
                                HStack {
                                    Image(systemName: "tv")
                                    Text(address).font(.system(size: 15, weight: .medium))
                                    Spacer()
                                    Text("配对").font(.system(size: 12)).foregroundColor(.white.opacity(0.5))
                                }
                                .padding(14)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .tint(.white)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(store.paired ? "已配对过，可以直接连接" : "首次使用要在电视上确认 6 位配对码")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.45))
                    Text("连不上先看：设置 → 隐私与安全性 → 本地网络，允许本 App")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.35))
                }
                .padding(.top, 4)

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 20)
        }
    }
}

struct PairCodeView: View {
    @ObservedObject var store: TVStore

    var body: some View {
        VStack(spacing: 18) {
            Text("输入电视上的配对码")
                .font(.system(size: 20, weight: .semibold))
            Text("电视屏幕上会显示 6 位十六进制码，例如 A1B2C3")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            TextField("A1B2C3", text: $store.codeInput)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .multilineTextAlignment(.center)
                .font(.system(size: 28, weight: .bold, design: .monospaced))
                .padding(16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            Button {
                store.submitCode()
            } label: {
                Text("提交")
                    .font(.system(size: 16, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 14)
                    )
            }
            .tint(.white)
        }
        .padding(22)
        .presentationDetents([.height(320)])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 遥控面板

struct RemoteView: View {
    @ObservedObject var store: TVStore

    var body: some View {
        VStack(spacing: 0) {
            header

            Spacer(minLength: 8)

            DPad { store.send($0) }

            Spacer(minLength: 10)

            HStack(spacing: 22) {
                RoundKey(title: "返回", icon: "arrow.uturn.backward") { store.send(4) }
                RoundKey(title: "主页", icon: "house") { store.send(3) }
                RoundKey(title: "菜单", icon: "line.3.horizontal") { store.send(82) }
            }

            HStack(spacing: 14) {
                RoundKey(title: "音量-", icon: "speaker.minus") { store.send(25) }
                RoundKey(title: "静音", icon: store.volumeMuted ? "speaker.slash.fill" : "speaker.slash") { store.send(91) }
                RoundKey(title: "音量+", icon: "speaker.plus") { store.send(24) }
                RoundKey(title: "电源", icon: "power") { store.send(26) }
            }
            .padding(.top, 14)

            HStack(spacing: 22) {
                RoundKey(title: "快退", icon: "backward") { store.send(89) }
                RoundKey(title: "播放", icon: "playpause") { store.send(85) }
                RoundKey(title: "快进", icon: "forward") { store.send(90) }
            }
            .padding(.top, 14)

            volumeBar
                .padding(.top, 16)
                .padding(.horizontal, 24)
        }
        .padding(.bottom, 22)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(store.statusColor)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.deviceName.isEmpty ? store.host : store.deviceName)
                    .font(.system(size: 15, weight: .semibold))
                Text(store.statusText)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.45))
            }
            Spacer()
            Button {
                store.disconnect()
            } label: {
                Text("断开")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .tint(.white.opacity(0.8))
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var volumeBar: some View {
        VStack(spacing: 6) {
            HStack {
                Text("电视音量")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.4))
                Spacer()
                Text(store.volumeMax > 0 ? "\(store.volumeLevel)/\(store.volumeMax)" : "等待电视回报")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.4))
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                        .frame(width: store.volumeMax > 0
                               ? geometry.size.width * CGFloat(min(1, Double(store.volumeLevel) / Double(store.volumeMax)))
                               : 0)
                }
            }
            .frame(height: 6)
        }
    }
}

struct DPad: View {
    let action: (Int) -> Void

    var body: some View {
        VStack(spacing: 6) {
            CircleKey(icon: "chevron.up", size: 74) { action(19) }
            HStack(spacing: 6) {
                CircleKey(icon: "chevron.left", size: 74) { action(21) }
                CircleKey(icon: "circle.fill", size: 92, isPrimary: true) { action(23) }
                CircleKey(icon: "chevron.right", size: 74) { action(22) }
            }
            CircleKey(icon: "chevron.down", size: 74) { action(20) }
        }
    }
}

struct CircleKey: View {
    let icon: String
    let size: CGFloat
    var isPrimary: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(isPrimary
                          ? AnyShapeStyle(LinearGradient(colors: [.blue.opacity(0.85), .purple.opacity(0.85)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(.ultraThinMaterial))
                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.8))
                Image(systemName: icon)
                    .font(.system(size: isPrimary ? 26 : 22, weight: .semibold))
                    .foregroundColor(.white.opacity(isPrimary ? 0.95 : 0.85))
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
    }
}

struct RoundKey: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                Text(title)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.5))
            }
            .frame(width: 62, height: 62)
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 0.8))
            .foregroundColor(.white.opacity(0.9))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 日志

struct LogView: View {
    @ObservedObject var store: TVStore
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(store.logText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .textSelection(.enabled)
            }
            .background(Color.black)
            .navigationTitle("诊断日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(copied ? "已复制" : "复制全部") {
                        UIPasteboard.general.string = store.logText
                        copied = true
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
