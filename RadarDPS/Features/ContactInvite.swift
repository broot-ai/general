import SwiftUI
import ContactsUI
import MessageUI

struct ContactPicker: UIViewControllerRepresentable {
    let onPick: (String, [String]) -> Void
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let p = CNContactPickerViewController()
        p.delegate = context.coordinator
        p.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        p.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        p.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
        return p
    }
    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}
    func makeCoordinator() -> C { C(self) }
    final class C: NSObject, CNContactPickerDelegate {
        let parent: ContactPicker
        init(_ p: ContactPicker) { parent = p }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            parent.onPick(contact.givenName.isEmpty ? CNContactFormatter.string(from: contact, style: .fullName) ?? "" : contact.givenName, contact.phoneNumbers.map { $0.value.stringValue })
        }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect prop: CNContactProperty) {
            guard let num = prop.value as? CNPhoneNumber else { return }
            parent.onPick(prop.contact.givenName, [num.stringValue])
        }
    }
}

struct MessageComposer: UIViewControllerRepresentable {
    let recipients: [String]
    let body: String
    let done: (Bool) -> Void
    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        vc.recipients = recipients
        vc.body = body
        vc.messageComposeDelegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: MFMessageComposeViewController, context: Context) {}
    func makeCoordinator() -> C { C(done) }
    final class C: NSObject, MFMessageComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(_ d: @escaping (Bool) -> Void) { done = d }
        func messageComposeViewController(_ vc: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            vc.dismiss(animated: true)
            done(result == .sent)
        }
    }
}

struct InviteDraft: Identifiable {
    let id = UUID()
    let phones: [String]
    let text: String
}

@MainActor
enum ContactInvite {
    static func text(name: String, link: String) -> String {
        let hi = name.isEmpty ? "Привет!" : "\(name), привет!"
        return "\(hi) Я пользуюсь «Радаром ДПС»: водители отмечают посты ДПС и камеры, а приложение предупреждает голосом. Вступай по моей ссылке: \(link)"
    }

    static func newLink() async -> String? {
        guard let r: NewInvitesResp = try? await API.shared.post("/api/invites", ["count": 1]) else { return nil }
        return r.links.first
    }
}
