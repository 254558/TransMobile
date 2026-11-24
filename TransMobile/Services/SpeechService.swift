import AVFoundation

/// 单词发音（iOS 自带语音引擎：离线、即时、零费用）
enum SpeechService {
    private static let synthesizer = AVSpeechSynthesizer()

    static func speak(_ text: String, english: Bool) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: english ? "en-US" : "zh-CN")
        utterance.rate = 0.42  // 稍慢，便于听清单词
        synthesizer.speak(utterance)
    }
}
