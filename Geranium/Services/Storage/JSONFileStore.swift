//
//  JSONFileStore.swift
//  Andromeda
//
//  Generic JSON file persistence. Callers pass the same encoder/decoder
//  configuration that was used before the refactor so on-disk formats stay
//  unchanged.
//

import Foundation

struct JSONFileStore<Value: Codable> {
    let url: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(url: URL, encoder: JSONEncoder = JSONEncoder(), decoder: JSONDecoder = JSONDecoder()) {
        self.url = url
        self.encoder = encoder
        self.decoder = decoder
    }

    /// Returns nil when no file exists at `url`.
    func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        let data = try Data(contentsOf: url)
        return try decoder.decode(Value.self, from: data)
    }

    func save(_ value: Value) throws {
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }
}
