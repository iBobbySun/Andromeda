//
//  PlistSupport.swift
//  AndromedaCore
//
//  Pure plist helpers shared by the DaemonMan, Supervise and ByeTime tools.
//  File and RootHelper I/O stays in the app-side PlistService.
//

import Foundation

public enum PlistCodingError: Error, Equatable {
    case invalidFormat
    case encodingFailed
}

public enum PlistCoding {
    /// Decodes an XML/binary plist whose top-level object is a dictionary.
    public static func decodeDictionary(from data: Data) throws -> [String: Any] {
        let object: Any
        do {
            object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        } catch {
            throw PlistCodingError.invalidFormat
        }
        guard let dictionary = object as? [String: Any] else {
            throw PlistCodingError.invalidFormat
        }
        return dictionary
    }

    /// Encodes a dictionary as an XML plist.
    public static func encodeXML(_ dictionary: [String: Any]) throws -> Data {
        do {
            return try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
        } catch {
            throw PlistCodingError.encodingFailed
        }
    }
}

/// Contents of CloudConfigurationDetails.plist written by the Supervise feature.
public enum SupervisionConfiguration {
    public static func makePlistDictionary(organizationName: String?, supervised: Bool) -> [String: Any] {
        var dictionary: [String: Any] = [
            "AllowPairing": true,
            "CloudConfigurationUIComplete": true,
            "ConfigurationSource": 0,
            "IsSupervised": supervised,
            "PostSetupProfileWasInstalled": true,
        ]
        if supervised, let organizationName, !organizationName.isEmpty {
            dictionary["OrganizationName"] = organizationName
        }
        return dictionary
    }
}

/// Pure mutations for launchd's disabled.plist.
public enum DisabledDaemons {
    public static func setting(_ label: String, disabled: Bool, in dictionary: [String: Any]) -> [String: Any] {
        var updated = dictionary
        updated[label] = disabled
        return updated
    }

    /// Removes labels from a launchd disabled.plist dictionary. Handles the
    /// label -> Bool layout used by DaemonMan and also filters the legacy
    /// dictionary[""] = [String] array layout when present.
    public static func removing(labels: [String], from dictionary: [String: Any]) -> [String: Any] {
        var updated = dictionary
        if let legacyArray = updated[""] as? [String] {
            updated[""] = legacyArray.filter { !labels.contains($0) }
        }
        for label in labels {
            updated.removeValue(forKey: label)
        }
        return updated
    }
}
