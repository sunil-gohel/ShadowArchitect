import AVFoundation
import UIKit

/// Haptics and synthesized sound effects. Respects the Settings toggles and the
/// ring/silent switch (ambient audio session), so it never interrupts the player's music.
@MainActor
final class Feedback {
    static let shared = Feedback()

    enum Sound: CaseIterable {
        case move, rotate, blocked, light, select, solved
        /// The shadow just got noticeably closer to the target.
        case near
    }

    static let soundKey = "settings.sound"
    static let hapticsKey = "settings.haptics"

    private var soundOn: Bool { UserDefaults.standard.object(forKey: Self.soundKey) as? Bool ?? true }
    private var hapticsOn: Bool { UserDefaults.standard.object(forKey: Self.hapticsKey) as? Bool ?? true }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    /// Synthesized lazily per world, then cached.
    private var buffers: [BufferKey: AVAudioPCMBuffer] = [:]
    private struct BufferKey: Hashable {
        let world: Int
        let sound: Sound
    }

    /// The world whose sound palette plays. Set when a level opens.
    var world = 1
    private var started = false

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let notify = UINotificationFeedbackGenerator()

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.5
    }

    func play(_ sound: Sound) {
        if hapticsOn {
            switch sound {
            case .move, .select: light.impactOccurred(intensity: 0.6)
            case .rotate, .light: rigid.impactOccurred(intensity: 0.7)
            case .blocked: notify.notificationOccurred(.warning)
            case .near: soft.impactOccurred(intensity: 1)
            case .solved: notify.notificationOccurred(.success)
            }
        }
        guard soundOn else { return }
        let key = BufferKey(world: world, sound: sound)
        let buffer = buffers[key] ?? Self.synthesize(sound, palette: .forWorld(world), format: format)
        buffers[key] = buffer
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

    // MARK: - Synthesis

    /// A world's sound: its key, scale, tone color and how long notes ring.
    struct Palette {
        /// Frequency of scale degree 0, in Hz.
        let root: Double
        /// Semitone offsets of one octave of the scale.
        let scale: [Int]
        /// Semitones of the solve chord (arpeggiated, then held together).
        let chord: [Int]
        /// Overtones as (frequency ratio, amplitude). Non-integer ratios sound bell-like.
        let partials: [(ratio: Double, amp: Double)]
        /// Higher = shorter, drier notes.
        let decay: Double
        /// A second voice detuned by this many cents (0 = single voice).
        let detune: Double

        static func forWorld(_ world: Int) -> Palette {
            switch world {
            case 1: // Dawn: bright, pure plinks in C major pentatonic.
                Palette(root: 523.25, scale: [0, 2, 4, 7, 9], chord: [0, 4, 7, 12],
                        partials: [(1, 1)], decay: 18, detune: 0)
            case 2: // Noon: warmer and rounder, D major.
                Palette(root: 587.33, scale: [0, 2, 4, 5, 7, 9, 11], chord: [0, 4, 7, 12, 16],
                        partials: [(1, 1), (2, 0.25), (3, 0.12)], decay: 14, detune: 0)
            case 3: // Dusk: lower, softer, longer tails in A dorian, minor chord.
                Palette(root: 440, scale: [0, 2, 3, 5, 7, 9, 10], chord: [0, 3, 7, 10, 14],
                        partials: [(1, 1), (2, 0.15)], decay: 9, detune: 6)
            default: // Twin Suns: two detuned bell voices in F lydian.
                Palette(root: 698.46, scale: [0, 2, 4, 6, 7, 9, 11], chord: [0, 4, 7, 11, 18],
                        partials: [(1, 1), (2.76, 0.18), (5.4, 0.06)], decay: 12, detune: 9)
            }
        }

        /// Frequency of a scale degree; degrees past the scale wrap into higher octaves.
        func freq(degree: Int) -> Double {
            let n = scale.count
            let octave = Int((Double(degree) / Double(n)).rounded(.down))
            let semis = scale[((degree % n) + n) % n] + 12 * octave
            return root * pow(2, Double(semis) / 12)
        }

        func freq(semitones: Int) -> Double { root * pow(2, Double(semitones) / 12) }
    }

    private struct Note {
        let freq: Double
        let start: Double
        let length: Double
        var gain = 1.0
    }

    /// Builds one sound from the palette. Moves walk up the scale, the solve plays its
    /// chord as an arpeggio and then holds it.
    private static func synthesize(_ s: Sound, palette p: Palette, format: AVAudioFormat) -> AVAudioPCMBuffer {
        let ring = 18 / p.decay // > 1 for worlds with longer tails
        var notes: [Note]
        switch s {
        case .move: notes = [Note(freq: p.freq(degree: 2), start: 0, length: 0.07 * ring)]
        case .select: notes = [Note(freq: p.freq(degree: 4), start: 0, length: 0.05 * ring, gain: 0.8)]
        case .rotate: notes = [Note(freq: p.freq(degree: 0), start: 0, length: 0.06 * ring),
                               Note(freq: p.freq(degree: 3), start: 0.04, length: 0.08 * ring)]
        case .light: notes = [Note(freq: p.freq(degree: -3), start: 0, length: 0.12 * ring),
                              Note(freq: p.freq(degree: 1), start: 0.05, length: 0.14 * ring)]
        case .blocked: notes = [Note(freq: p.freq(semitones: -17), start: 0, length: 0.12 * ring)]
        case .near: notes = [Note(freq: p.freq(degree: 2), start: 0, length: 0.08 * ring, gain: 0.8),
                             Note(freq: p.freq(degree: 4), start: 0.06, length: 0.1 * ring, gain: 0.8)]
        case .solved:
            let step = 0.1
            notes = p.chord.enumerated().map { i, semis in
                Note(freq: p.freq(semitones: semis), start: Double(i) * step, length: 0.3 * ring)
            }
            let hold = Double(p.chord.count) * step + 0.05
            notes += p.chord.map { Note(freq: p.freq(semitones: $0), start: hold, length: 0.9 * ring, gain: 0.45) }
        }

        let sr = format.sampleRate
        let total = notes.map { $0.start + $0.length }.max() ?? 0.1
        let frames = AVAudioFrameCount(total * sr)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let data = buffer.floatChannelData![0]
        for i in 0..<Int(frames) { data[i] = 0 }

        let partialSum = p.partials.reduce(0) { $0 + $1.amp }
        let detuneRatio = pow(2, p.detune / 1200)
        for n in notes {
            let s0 = Int(n.start * sr), count = Int(n.length * sr)
            for k in 0..<count where s0 + k < Int(frames) {
                let t = Double(k) / sr
                // Decays over the note's length (longer in worlds with a lower `decay`), with a tiny attack.
                let env = exp(-t * 18 / n.length) * min(1, t * 400)
                var v = 0.0
                for partial in p.partials {
                    v += sin(2 * .pi * n.freq * partial.ratio * t) * partial.amp
                    if p.detune > 0 {
                        v += sin(2 * .pi * n.freq * detuneRatio * partial.ratio * t) * partial.amp
                    }
                }
                v /= partialSum * (p.detune > 0 ? 2 : 1)
                data[s0 + k] += Float(v * env * 0.35 * n.gain)
            }
        }

        // Keep chords from clipping.
        var peak: Float = 0
        for i in 0..<Int(frames) { peak = max(peak, abs(data[i])) }
        if peak > 0.8 {
            let g = 0.8 / peak
            for i in 0..<Int(frames) { data[i] *= g }
        }
        return buffer
    }
}
