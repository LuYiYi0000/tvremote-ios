import Foundation
import Security

/// 与电视的遥控会话（端口 6466，remotemessage 协议）
final class RemoteClient {
    enum Status: Equatable {
        case idle
        case connecting
        case connected          // TLS 通了，可以直接发按键
        case ready              // 收到 remote_start
        case failed(String)
    }

    static let port: UInt16 = 6466
    // PING 1 | KEY 2 | POWER 32 | VOLUME 64 | APP_LINK 512
    static let features = 611

    private let host: String
    private let identity: SecIdentity
    private var channel: TLSChannel?
    private var connecting = false

    var onStatus: ((Status) -> Void)?
    var onVolume: ((Int, Int, Bool) -> Void)?
    var onDeviceInfo: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    init(host: String, identity: SecIdentity) {
        self.host = host
        self.identity = identity
    }

    func connect() {
        guard !connecting else { return }
        if let channel = channel {
            channel.close()
            self.channel = nil
        }
        connecting = true
        onStatus?(.connecting)
        onLog?("正在连接 \(host):6466 遥控端口")

        let channel = TLSChannel(host: host, port: RemoteClient.port, identity: identity)
        channel.onLog = { [weak self] text in self?.onLog?(text) }
        channel.onReady = { [weak self] in
            guard let self = self else { return }
            self.connecting = false
            self.onLog?("遥控通道就绪，可以发按键了")
            self.onStatus?(.connected)
        }
        channel.onFrame = { [weak self] frame in
            self?.handle(frame: frame)
        }
        channel.onClosed = { [weak self] reason in
            guard let self = self else { return }
            self.connecting = false
            self.channel = nil
            if case .failed = self.currentStatus { return }
            self.onStatus?(.failed(reason))
        }
        self.channel = channel
        channel.start()
    }

    private var currentStatus: Status = .idle

    func disconnect() {
        channel?.close()
        channel = nil
        connecting = false
        currentStatus = .idle
        onStatus?(.idle)
    }

    var isUsable: Bool {
        return channel != nil
    }

    func sendKey(_ keyCode: Int) {
        guard let channel = channel else {
            onLog?("还没连上电视，按键没发出去")
            return
        }
        var inject = ProtoWriter()
        inject.uint(1, keyCode)   // key_code
        inject.uint(2, 3)         // direction = SHORT

        var message = ProtoWriter()
        message.raw(10, inject.data)
        channel.send(message.data)
        onLog?("→ 键码 \(keyCode)")
    }

    func launchAppLink(_ link: String) {
        guard let channel = channel else { return }
        var request = ProtoWriter()
        request.string(1, link)
        var message = ProtoWriter()
        message.raw(90, request.data)
        channel.send(message.data)
        onLog?("→ app_link \(link)")
    }

    private func handle(frame: Data) {
        let fields = ProtoReader.parse(frame)

        if let configureField = ProtoReader.first(fields, 1) {
            let nested = ProtoReader.parse(configureField.bytes)
            let tvFeatures = ProtoReader.intValue(nested, 1) ?? 0
            if let deviceField = ProtoReader.first(nested, 2) {
                let info = ProtoReader.parse(deviceField.bytes)
                let vendor = ProtoReader.stringValue(info, 2) ?? ""
                let model = ProtoReader.stringValue(info, 1) ?? ""
                let name = [vendor, model].filter { !$0.isEmpty }.joined(separator: " ")
                onDeviceInfo?(name.isEmpty ? "Android TV" : name)
            }
            onLog?("电视支持的特性位 \(tvFeatures)")

            var info = ProtoWriter()
            info.uint(3, 1)              // unknown1
            info.string(4, "1")          // unknown2
            info.string(5, "atvremote")  // package_name
            info.string(6, "1.0.0")      // app_version

            var reply = ProtoWriter()
            reply.uint(1, RemoteClient.features & tvFeatures)
            reply.raw(2, info.data)

            var message = ProtoWriter()
            message.raw(1, reply.data)
            channel?.send(message.data)
            onLog?("已回 configure（特性 \(RemoteClient.features & tvFeatures)）")
            return
        }

        if ProtoReader.first(fields, 2) != nil {
            var active = ProtoWriter()
            active.uint(1, RemoteClient.features)
            var message = ProtoWriter()
            message.raw(2, active.data)
            channel?.send(message.data)
            return
        }

        if let pingField = ProtoReader.first(fields, 8) {
            let nested = ProtoReader.parse(pingField.bytes)
            let value = ProtoReader.intValue(nested, 1) ?? 0
            var pong = ProtoWriter()
            pong.uint(1, value)
            var message = ProtoWriter()
            message.raw(9, pong.data)
            channel?.send(message.data)
            return
        }

        if let startField = ProtoReader.first(fields, 40) {
            let nested = ProtoReader.parse(startField.bytes)
            let started = (ProtoReader.intValue(nested, 1) ?? 0) != 0
            onLog?("电视回报 remote_start，屏幕\(started ? "亮着" : "关闭")")
            currentStatus = .ready
            onStatus?(.ready)
            return
        }

        if let volumeField = ProtoReader.first(fields, 50) {
            let nested = ProtoReader.parse(volumeField.bytes)
            let maxLevel = ProtoReader.intValue(nested, 6) ?? 0
            let level = ProtoReader.intValue(nested, 7) ?? 0
            let muted = (ProtoReader.intValue(nested, 8) ?? 0) != 0
            onVolume?(level, maxLevel, muted)
            return
        }

        if let errorField = ProtoReader.first(fields, 3) {
            onLog?("电视报错：\(errorField.bytes.map { String(format: "%02x", $0) }.joined())")
            return
        }

        let unknown = fields.map { $0.number }
        if !unknown.isEmpty {
            onLog?("收到未处理的消息字段 \(unknown)")
        }
    }
}
