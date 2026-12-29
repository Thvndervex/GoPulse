import AVFoundation
import UserNotifications

/// Avisos: notificación en pantalla y voz por el audio activo (intercomunicador, audífonos o CarPlay).
final class Announcer: NSObject, AVSpeechSynthesizerDelegate, UNUserNotificationCenterDelegate {
    static let shared = Announcer()
    private let synthesizer = AVSpeechSynthesizer()

    private override init() {
        super.init()
        synthesizer.delegate = self
        UNUserNotificationCenter.current().delegate = self
    }

    func requestPermission(_ done: @escaping () -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            DispatchQueue.main.async(execute: done)
        }
    }

    /// Muestra y dice la misma frase, la que hayas personalizado.
    func alert(_ kind: AlertKind, title: String, level: Int?, place: String = "", memoryMinutes: Int? = nil) {
        let phrase = kind.text(level: level, place: place, memoryMinutes: memoryMinutes)
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = phrase
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        if AppSettings.shared.speak { say(phrase) }
    }

    func say(_ text: String) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .voicePrompt,
                                    options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try session.setActive(true)
        } catch {
            GoProMonitor.shared.log("Audio no disponible: \(error.localizedDescription)")
        }
        let utterance = AVSpeechUtterance(string: text.replacingOccurrences(of: "%", with: " por ciento"))
        utterance.voice = AVSpeechSynthesisVoice(language: "es-MX")
        utterance.preUtteranceDelay = 0.4
        synthesizer.speak(utterance)
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard !self.synthesizer.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
