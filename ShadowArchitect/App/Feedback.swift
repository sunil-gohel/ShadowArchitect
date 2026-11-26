import AVFoundation
import UIKit

/// Haptics and synthesized sound effects. Respects the Settings toggles and the
/// ring/silent switch (ambient audio session), so it never interrupts the player's music.
@MainActor
final class Feedback {
    static let shared = Feedback()

    enum Sound: CaseIterable {
        case move, rotate, blocked, light, select, solved
    }

    static let soundKey = "settings.sound"
    static let hapticsKey = "settings.haptics"

    private var soundOn: Bool { UserDefaults.standard.object(forKey: Self.soundKey) as? Bool ?? true }
    private var hapticsOn: Bool { UserDefaults.standard.object(forKey: Self.hapticsKey) as? Bool ?? true }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffers: [Sound: AVAudioPCMBuffer] = [:]
    private var started = false

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let notify = UINotificationFeedbackGenerator()

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.5
        for s in Sound.allCases { buffers[s] = Self.synthesize(s, format: format) }
    }

    func play(_ sound: Sound) {
        if hapticsOn {
            switch sound {
            case .move, .select: light.impactOccurred(intensity: 0.6)
            case .rotate, .light: rigid.impactOccurred(intensity: 0.7)
            case .blocked: notify.notificationOccurred(.warning)
            case .solved: notify.notificationOccurred(.success)
            }
        }
        guard soundOn, let buffer = buffers[sound] else { return }
        if !started {
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                try engine.start()
                started = true
            } catch {
                return
            }
        }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    /// Short sine "plinks" with an exponential decay; the solve sound is a rising arpeggio.
    private static func synthesize(_ s: Sound, format: AVAudioFormat) -> AVAudioPCMBuffer {
        let notes: [(freq: Double, start: Double, length: Double)]
        switch s {
        case .move: notes = [(660, 0, 0.07)]
        case .select: notes = [(880, 0, 0.05)]
        case .rotate: notes = [(523, 0, 0.06), (784, 0.04, 0.08)]
        case .light: notes = [(392, 0, 0.12), (587, 0.05, 0.14)]
        case .blocked: notes = [(196, 0, 0.12)]
        case .solved: notes = [(523, 0, 0.3), (659, 0.1, 0.3), (784, 0.2, 0.35), (1046, 0.32, 0.5)]
        }
        let sr = format.sampleRate
        let total = notes.map { $0.start + $0.length }.max() ?? 0.1
        let frames = AVAudioFrameCount(total * sr)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let data = buffer.floatChannelData![0]
        for i in 0..<Int(frames) { data[i] = 0 }
        for n in notes {
            let s0 = Int(n.start * sr), count = Int(n.length * sr)
            for k in 0..<count where s0 + k < Int(frames) {
                let t = Double(k) / sr
                let env = exp(-t * 18 / n.length) * min(1, t * 400)
                data[s0 + k] += Float(sin(2 * .pi * n.freq * t) * env * 0.35)
            }
        }
        return buffer
    }
}
