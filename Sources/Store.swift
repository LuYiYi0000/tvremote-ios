import Foundation
import SwiftUI
import Security

@MainActor
final class TVStore: ObservableObject {
    enum Stage: Equatable {
        case setup
        case remote
    }

    @Published var stage: Stage = .setup
    @Published var host: String = UserDefaults.standard.string(forKey: "tv.host") ?? ""
    @Published var clientName: String = UserDefaults.standard.string(forKey: "tv.name") ?? "Doubao Remote"
    @Published var paired: Bool = UserDefaults.standard.bool(forKey: "tv.paired")
    @Published var scanning = false
    @Published var scanText = ""
    @Published var foundHosts: [String] = []
    @Published var pairingInFlight = false
    @Published var codePrompt = false
    @Published var codeInput = ""
    @Published var status: RemoteClient.Status = .idle
    @Published var deviceName = ""
    @Published var volumeLevel = 0
    @Published var volumeMax = 0
    @Published var volumeMuted = false
    @Published var logs: [String] = []

    private var client: RemoteClient?
    private var pairing: PairingClient?
    private var identity: SecIdentity?

    init() {
        log("启动，本机网段候选 \(Discovery.candidates().count) 个地址")
    }

    var statusText: String {
        switch status {
        case .idle: return "未连接"
        case .connecting: return "连接中…"
        case .connected: return "已连接"
        case .ready: return "已就绪"
        case .failed(let reason): return "断开：\(reason)"
        }
    }

    var statusColor: Color {
        switch status {
        case .ready, .connected: return .green
        case .connecting: return .orange
        case .failed: return .red
        case .idle: return .gray
        }
    }

    func log(_ text: String) {
        let stamp = Self.formatter.string(from: Date())
        logs.append("[\(stamp)] \(text)")
        if logs.count > 400 { logs.removeFirst(logs.count - 400) }
        print("[TV] \(text)")
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func loadIdentity() -> SecIdentity? {
        if let identity = identity { return identity }
        identity = ClientCertificate.loadIdentity()
        if identity == nil { log("读取 client.p12 失败：\(ClientCertificate.lastError)") }
        return identity
    }

    // MARK: - 扫描

    func startScan() {
        guard !scanning else { return }
        scanning = true
        foundHosts = []
        scanText = "正在扫描局域网…"
        log("开始扫描局域网 6466/6467 端口")
        Discovery.scan(progress: { [weak self] done, total in
            self?.scanText = "已探测 \(done)/\(total)"
        }, found: { [weak self] host in
            guard let self = self else { return }
            if !self.foundHosts.contains(host) {
                self.foundHosts.append(host)
                self.log("发现候选设备 \(host)")
            }
        }, completion: { [weak self] in
            guard let self = self else { return }
            self.scanning = false
            self.scanText = self.foundHosts.isEmpty ? "没扫到，检查电视和手机是否同一 Wi-Fi" : "共发现 \(self.foundHosts.count) 台候选"
            self.log(self.scanText)
        })
    }

    // MARK: - 配对

    func startPairing() {
        let target = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            log("先填电视 IP 或扫描")
            return
        }
        guard let identity = loadIdentity() else { return }
        host = target
        UserDefaults.standard.set(target, forKey: "tv.host")
        codePrompt = false
        codeInput = ""
        pairingInFlight = true

        let client = PairingClient(host: target, clientName: clientName, identity: identity)
        client.onLog = { [weak self] text in
            DispatchQueue.main.async { self?.log(text) }
        }
        client.onNeedCode = { [weak self] in
            DispatchQueue.main.async {
                self?.pairingInFlight = false
                self?.codePrompt = true
            }
        }
        client.onResult = { [weak self] ok, message in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pairingInFlight = false
                self.log(ok ? "配对完成" : "配对失败：\(message)")
                if ok {
                    self.paired = true
                    UserDefaults.standard.set(true, forKey: "tv.paired")
                    self.codePrompt = false
                    self.connectRemote()
                }
            }
        }
        pairing = client
        client.start()
    }

    func submitCode() {
        guard let pairing = pairing else { return }
        pairing.submit(code: codeInput)
        codeInput = ""
    }

    // MARK: - 遥控

    func connectRemote() {
        guard let identity = loadIdentity() else { return }
        let target = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }

        if let existing = client, existing.isUsable {
            log("已有连接，先断开再重连")
            existing.disconnect()
        }

        let client = RemoteClient(host: target, identity: identity)
        client.onLog = { [weak self] text in
            DispatchQueue.main.async { self?.log(text) }
        }
        client.onStatus = { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.status = status
                if case .failed = status {
                    self.stage = .setup
                } else {
                    self.stage = .remote
                }
            }
        }
        client.onDeviceInfo = { [weak self] name in
            DispatchQueue.main.async {
                self?.deviceName = name
                self?.log("电视：\(name)")
            }
        }
        client.onVolume = { [weak self] level, maxLevel, muted in
            DispatchQueue.main.async {
                self?.volumeLevel = level
                self?.volumeMax = maxLevel
                self?.volumeMuted = muted
            }
        }
        self.client = client
        client.connect()
    }

    func send(_ keyCode: Int) {
        client?.sendKey(keyCode)
    }

    func disconnect() {
        client?.disconnect()
        client = nil
        stage = .setup
        status = .idle
    }

    func clearLogs() { logs.removeAll() }

    var logText: String { logs.joined(separator: "\n") }
}
