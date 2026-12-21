import UIKit
import SwiftUI
import CoreLocation
import MobileCoreServices
import UniformTypeIdentifiers
import AndromedaCore

class ActionViewController: UIViewController {

    @IBOutlet weak var imageView: UIImageView!
    @IBOutlet weak var textField: UITextField!
    var latitudeDouble: Double = 0.0
    var longitudeDouble: Double = 0.0
    override func viewDidLoad() {
        super.viewDidLoad()
    }

    // Helper method to extract query parameters from URL
    private func getParameter(from url: URL, key: String) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let queryItems = components.queryItems else {
            return nil
        }
        
        return queryItems.first { $0.name == key }?.value
    }

    @IBAction func saveButtonPressed(_ sender: UIButton) {
        guard let sharedItems = extensionContext?.inputItems as? [NSExtensionItem] else {
            finish()
            return
        }
        let attachments = sharedItems.flatMap { $0.attachments ?? [] }
        guard let provider = attachments.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.url.identifier as String)
        }) else {
            finish()
            return
        }
        let bookmarkName = textField.text ?? ""
        provider.loadItem(forTypeIdentifier: UTType.url.identifier as String, options: nil) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let url: URL?
                if let directURL = item as? URL {
                    url = directURL
                } else if let nsURL = item as? NSURL {
                    url = nsURL as URL
                } else {
                    url = nil
                }
                if let url = url,
                   let ll = self.getParameter(from: url, key: "ll") {
                    let parts = ll.components(separatedBy: ",")
                    if parts.count >= 2,
                       let latitude = Double(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)),
                       let longitude = Double(parts[1].trimmingCharacters(in: .whitespacesAndNewlines)) {
                        let wgsCoord = CoordTransform.mapToWgs84(
                            CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                            mode: .current
                        )
                        if !self.BookMarkSave(lat: wgsCoord.latitude, long: wgsCoord.longitude, name: bookmarkName) {
                            NSLog("BookMarkSave failed: App Group UserDefaults is unavailable")
                        }
                    }
                }
                self.finish()
            }
        }
    }

    @IBAction func done() {
        finish()
    }

    private func finish() {
        dismiss(animated: true) { [weak self] in
            guard let self = self else { return }
            self.extensionContext?.completeRequest(
                returningItems: self.extensionContext?.inputItems,
                completionHandler: nil
            )
        }
    }

    let sharedUserDefaultsSuiteName = "group.live.cclerc.geraniumBookmarks"

    func BookMarkSave(lat: Double, long: Double, name: String) -> Bool {
        guard let sharedUserDefaults = UserDefaults(suiteName: sharedUserDefaultsSuiteName) else {
            return false
        }
        let bookmark: [String: Any] = ["name": name, "lat": lat, "long": long]
        var bookmarks = BookMarkRetrieve()
        bookmarks.append(bookmark)
        sharedUserDefaults.set(bookmarks, forKey: "bookmarks")
        successVibrate()
        return true
    }

    func BookMarkRetrieve() -> [[String: Any]] {
        guard let sharedUserDefaults = UserDefaults(suiteName: sharedUserDefaultsSuiteName),
              let bookmarks = sharedUserDefaults.array(forKey: "bookmarks") else {
            return []
        }
        return bookmarks.compactMap { $0 as? [String: Any] }
    }
}

// shortened vibrate object
func successVibrate() {
    let generator = UINotificationFeedbackGenerator()
    generator.notificationOccurred(.success)
}
