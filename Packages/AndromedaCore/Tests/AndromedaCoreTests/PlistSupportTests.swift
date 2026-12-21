import XCTest
@testable import AndromedaCore

final class PlistSupportTests: XCTestCase {

    // MARK: - PlistCoding

    func testEncodeAndDecodeRoundTrip() throws {
        let original: [String: Any] = [
            "AllowPairing": true,
            "ConfigurationSource": 0,
            "OrganizationName": "Andromeda",
        ]

        let data = try PlistCoding.encodeXML(original)
        let decoded = try PlistCoding.decodeDictionary(from: data)

        XCTAssertEqual(decoded["AllowPairing"] as? Bool, true)
        XCTAssertEqual(decoded["ConfigurationSource"] as? Int, 0)
        XCTAssertEqual(decoded["OrganizationName"] as? String, "Andromeda")
    }

    func testDecodeRejectsInvalidData() {
        XCTAssertThrowsError(try PlistCoding.decodeDictionary(from: Data("not a plist".utf8))) { error in
            XCTAssertEqual(error as? PlistCodingError, .invalidFormat)
        }
    }

    func testDecodeRejectsNonDictionaryTopLevel() throws {
        let arrayData = try PropertyListSerialization.data(fromPropertyList: ["a", "b"], format: .xml, options: 0)
        XCTAssertThrowsError(try PlistCoding.decodeDictionary(from: arrayData)) { error in
            XCTAssertEqual(error as? PlistCodingError, .invalidFormat)
        }
    }

    func testDecodeBinaryPlistDictionary() throws {
        let original: [String: Any] = [
            "AllowPairing": true,
            "ConfigurationSource": 2,
            "OrganizationName": "Andromeda Binary",
            "Nested": ["flag": false],
        ]
        let binaryData = try PropertyListSerialization.data(fromPropertyList: original, format: .binary, options: 0)
        let decoded = try PlistCoding.decodeDictionary(from: binaryData)

        XCTAssertEqual(decoded["AllowPairing"] as? Bool, true)
        XCTAssertEqual(decoded["ConfigurationSource"] as? Int, 2)
        XCTAssertEqual(decoded["OrganizationName"] as? String, "Andromeda Binary")
        XCTAssertEqual((decoded["Nested"] as? [String: Bool])?["flag"], false)
    }

    // MARK: - SupervisionConfiguration

    func testSupervisionDefaultsMatchLegacyPlist() {
        let dictionary = SupervisionConfiguration.makePlistDictionary(organizationName: nil, supervised: true)

        XCTAssertEqual(dictionary["AllowPairing"] as? Bool, true)
        XCTAssertEqual(dictionary["CloudConfigurationUIComplete"] as? Bool, true)
        XCTAssertEqual(dictionary["ConfigurationSource"] as? Int, 0)
        XCTAssertEqual(dictionary["IsSupervised"] as? Bool, true)
        XCTAssertEqual(dictionary["PostSetupProfileWasInstalled"] as? Bool, true)
        XCTAssertNil(dictionary["OrganizationName"])
    }

    func testSupervisionWithOrganizationName() {
        let dictionary = SupervisionConfiguration.makePlistDictionary(organizationName: "Contoso", supervised: true)
        XCTAssertEqual(dictionary["OrganizationName"] as? String, "Contoso")
        XCTAssertEqual(dictionary["IsSupervised"] as? Bool, true)
    }

    func testSupervisionIgnoresEmptyOrganizationName() {
        let dictionary = SupervisionConfiguration.makePlistDictionary(organizationName: "", supervised: true)
        XCTAssertNil(dictionary["OrganizationName"])
    }

    func testUnsupervisedClearsSupervision() {
        let dictionary = SupervisionConfiguration.makePlistDictionary(organizationName: "Contoso", supervised: false)
        XCTAssertEqual(dictionary["IsSupervised"] as? Bool, false)
        XCTAssertNil(dictionary["OrganizationName"])
        XCTAssertEqual(dictionary["AllowPairing"] as? Bool, true)
        XCTAssertEqual(dictionary["PostSetupProfileWasInstalled"] as? Bool, true)
    }

    // MARK: - DisabledDaemons

    func testSettingAndClearingDaemonLabel() {
        let initial: [String: Any] = ["com.apple.homed": false]
        let disabled = DisabledDaemons.setting("com.apple.ScreenTimeAgent", disabled: true, in: initial)
        XCTAssertEqual(disabled["com.apple.ScreenTimeAgent"] as? Bool, true)
        XCTAssertEqual(disabled["com.apple.homed"] as? Bool, false)

        let enabledAgain = DisabledDaemons.setting("com.apple.ScreenTimeAgent", disabled: false, in: disabled)
        XCTAssertEqual(enabledAgain["com.apple.ScreenTimeAgent"] as? Bool, false)
    }

    func testRemovingLabelsFromDictionaryLayout() {
        let plist: [String: Any] = [
            "com.apple.ScreenTimeAgent": true,
            "com.apple.homed": true,
            "com.apple.UsageTrackingAgent": true,
        ]
        let updated = DisabledDaemons.removing(
            labels: ["com.apple.ScreenTimeAgent", "com.apple.homed"],
            from: plist
        )

        XCTAssertNil(updated["com.apple.ScreenTimeAgent"])
        XCTAssertNil(updated["com.apple.homed"])
        XCTAssertEqual(updated["com.apple.UsageTrackingAgent"] as? Bool, true)
    }

    func testRemovingLabelsFromLegacyArrayLayout() {
        let plist: [String: Any] = [
            "": ["com.apple.ScreenTimeAgent", "com.apple.homed", "com.apple.UsageTrackingAgent"],
            "com.apple.familycircled": true,
        ]
        let updated = DisabledDaemons.removing(
            labels: ["com.apple.ScreenTimeAgent", "com.apple.familycircled"],
            from: plist
        )

        XCTAssertEqual(updated[""] as? [String], ["com.apple.homed", "com.apple.UsageTrackingAgent"])
        XCTAssertNil(updated["com.apple.familycircled"])
    }
}
