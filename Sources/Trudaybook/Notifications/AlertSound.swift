import AppKit
import UserNotifications

@MainActor
enum AlertSound: String {
    case mail = "TrudaybookMail", meeting = "TrudaybookMeeting"

    private static let mailClip = Self.mail.load()
    private static let meetingClip = Self.meeting.load()

    private var resource: URL? { Bundle.main.url(forResource: rawValue, withExtension: "wav") }

    var macNotification: UNNotificationSound {
        guard resource != nil else { return .default }
        return UNNotificationSound(named: UNNotificationSoundName(rawValue + ".wav"))
    }

    func play() {
        guard let clip = self == .mail ? Self.mailClip : Self.meetingClip else {
            NSSound.beep()
            return
        }
        if !clip.isPlaying { clip.play() }
    }

    private func load() -> NSSound? {
        resource.flatMap { NSSound(contentsOf: $0, byReference: true) }
    }
}
