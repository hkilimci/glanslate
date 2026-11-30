import AVFAudio
import GlanslateCore
import Observation

/// Plays the current overlay's translation using a macOS speech voice.
@MainActor
@Observable
final class TranslationSpeech: NSObject, AVSpeechSynthesizerDelegate {
    @ObservationIgnored private lazy var synthesizer: AVSpeechSynthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()

    private var activeUtterance: AVSpeechUtterance?
    var isPlaying: Bool { activeUtterance != nil }

    func play(_ text: String, in language: Language) -> Bool {
        // The synthesizer can select the same voice for both Chinese script tags.
        let voiceCode = switch language {
        case .chineseSimplified: "zh-CN"
        case .chineseTraditional: "zh-TW"
        default: language.code
        }
        guard let voice = AVSpeechSynthesisVoice(language: voiceCode) else { return false }

        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        activeUtterance = utterance
        synthesizer.speak(utterance)
        return true
    }

    func stop() {
        guard isPlaying else { return }
        activeUtterance = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(utterance)
    }

    private nonisolated func finish(_ utterance: AVSpeechUtterance) {
        // Keep the callback's object alive across the hop and compare only its identity.
        nonisolated(unsafe) let finishedUtterance = utterance
        Task { @MainActor [weak self] in
            guard let self, activeUtterance === finishedUtterance else { return }
            activeUtterance = nil
        }
    }
}
