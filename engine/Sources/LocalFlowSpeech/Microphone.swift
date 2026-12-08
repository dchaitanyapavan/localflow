import AVFoundation
import LocalFlowCore

/// Records 16 kHz mono audio. The microphone is only open between start() and stop().
///
/// All state lives on `queue`, which is also where audio arrives.
public final class Microphone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    public enum Event: Sendable {
        case audio([Float])
        /// The microphone was unplugged and recording went on with another one.
        case switched(to: String)
        case failed(String)
    }

    public struct Device: Sendable, Hashable, Identifiable {
        public var id: String
        public var name: String
    }

    private let queue = DispatchQueue(label: "localflow.microphone", qos: .userInteractive)
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private var continuation: AsyncStream<Event>.Continuation?

    public override init() {
        super.init()
        // Capture converts to what the speech model needs.
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(disconnected), name: AVCaptureDevice.wasDisconnectedNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(runtimeError), name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    public static var devices: [Device] { captureDevices.map { Device(id: $0.uniqueID, name: $0.localizedName) } }

    /// Asks for permission the first time.
    public static func requestAccess() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    /// Open the microphone. `deviceID` nil picks one: the system default, unless that is Bluetooth, which starts
    /// slowly and drops music to call quality; then the built-in microphone.
    public func start(deviceID: String? = nil) -> AsyncStream<Event> {
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        queue.async { [self] in
            self.continuation?.finish()
            self.continuation = continuation
            guard let device = Self.pick(deviceID), use(device) else {
                continuation.yield(.failed("No microphone found"))
                return close()
            }
            session.startRunning()
        }
        return stream
    }

    /// Stop recording and end the stream.
    public func stop() { queue.async { self.close() } }

    private func close() {
        session.stopRunning()
        continuation?.finish()
        continuation = nil
    }

    private func use(_ device: AVCaptureDevice) -> Bool {
        if let current = session.inputs.first as? AVCaptureDeviceInput, current.device == device { return true }
        guard let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        return true
    }

    private static var captureDevices: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
    }

    private static func pick(_ id: String?) -> AVCaptureDevice? {
        let devices = captureDevices, system = AVCaptureDevice.default(for: .audio)
        if let chosen = devices.first(where: { $0.uniqueID == id }) { return chosen }
        let bluetooth = [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE]
        if let system, !bluetooth.contains(UInt32(bitPattern: system.transportType)) { return system }
        return devices.first { UInt32(bitPattern: $0.transportType) == kAudioDeviceTransportTypeBuiltIn } ?? system ?? devices.first
    }

    @objc private func disconnected(_ note: Notification) {
        let lost = (note.object as? AVCaptureDevice)?.uniqueID
        queue.async { [self] in
            guard let current = session.inputs.first as? AVCaptureDeviceInput, current.device.uniqueID == lost else { return }
            session.removeInput(current)
            guard let continuation else { return }
            guard let next = Self.pick(nil), use(next) else {
                continuation.yield(.failed("The microphone was disconnected"))
                return close()
            }
            if !session.isRunning { session.startRunning() }
            continuation.yield(.switched(to: next.localizedName))
        }
    }

    @objc private func runtimeError(_ note: Notification) {
        let message = (note.userInfo?[AVCaptureSessionErrorKey] as? any Error)?.localizedDescription ?? "The microphone stopped working"
        queue.async { [self] in
            continuation?.yield(.failed(message))
            close()
        }
    }

    public func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let continuation, let block = buffer.dataBuffer else { return }
        var samples = [Float](repeating: 0, count: block.dataLength / MemoryLayout<Float>.stride)
        let status = samples.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
        }
        if status == noErr, !samples.isEmpty { continuation.yield(.audio(samples)) }
    }
}
