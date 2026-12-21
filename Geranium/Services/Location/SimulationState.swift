//
//  SimulationState.swift
//  Andromeda
//
//  Main-actor UI state for single-point location simulation.
//

import Combine
import CoreLocation
import Foundation

@MainActor
final class SimulationState: ObservableObject {
    static let shared = SimulationState()

    @Published private(set) var isSimulating: Bool = false
    @Published private(set) var lastSimulatedLocation: CLLocation? = nil

    private init() {}

    func update(simulating: Bool, location: CLLocation? = nil) {
        if let location = location {
            lastSimulatedLocation = location
        }
        isSimulating = simulating
    }

    /// Thread-safe entry point for services that may call from any queue.
    nonisolated static func publish(simulating: Bool, location: CLLocation? = nil) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                shared.update(simulating: simulating, location: location)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    shared.update(simulating: simulating, location: location)
                }
            }
        }
    }
}
