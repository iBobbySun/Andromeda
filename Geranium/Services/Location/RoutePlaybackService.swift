//
//  RoutePlaybackService.swift
//  Andromeda
//
//  Owns the 1 Hz playback timer, background location keep-alive and background
//  task used while replaying a route. Route planning and UI state stay in
//  RouteSimulator.
//

import CoreLocation
import Foundation
import UIKit

final class RoutePlaybackService: NSObject, CLLocationManagerDelegate {
    /// Jittered WGS-84 coordinate that was injected into the simulation.
    var onLocation: ((CLLocationCoordinate2D) -> Void)?
    /// Called after advancing to a new point with (pointIndex, totalPoints, progress).
    var onProgress: ((Int, Int, Double) -> Void)?
    /// Called when the route has been fully played.
    var onFinished: (() -> Void)?

    private var timer: Timer?
    private var altitude: Double = 0.0
    private var routePoints: [CLLocationCoordinate2D] = []
    private var currentPointIndex: Int = 0
    private var isPaused = false

    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private let locationManager = CLLocationManager()
    private let updateInterval: TimeInterval = 1.0

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true
    }

    func start(points: [CLLocationCoordinate2D], altitude: Double) {
        guard !points.isEmpty else { return }
        timer?.invalidate()
        timer = nil
        routePoints = points
        self.altitude = altitude
        currentPointIndex = 0
        isPaused = false

        // Request "Always" authorization for background playback.
        locationManager.requestAlwaysAuthorization()
        locationManager.startUpdatingLocation()

        startBackgroundTask()
        updateLocation(at: 0)
        startTimer()
    }

    /// Toggles pause and returns the new paused state.
    @discardableResult
    func togglePause() -> Bool {
        if isPaused {
            isPaused = false
            startBackgroundTask()
            startTimer()
        } else {
            isPaused = true
            timer?.invalidate()
            timer = nil
            endBackgroundTask()
        }
        return isPaused
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isPaused = false
        currentPointIndex = 0
        routePoints = []
        locationManager.stopUpdatingLocation()
        endBackgroundTask()
        SimulationService.stop()
    }

    // MARK: - Timer

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: updateInterval, repeats: true) { [weak self] _ in
            self?.advanceToNextPoint()
        }
        if let timer = timer {
            RunLoop.current.add(timer, forMode: .common)
        }
    }

    private func advanceToNextPoint() {
        currentPointIndex += 1

        if currentPointIndex >= routePoints.count {
            // Route completed: stop the timer and background updates but do
            // NOT stop location simulation so the fake location stays at the
            // destination.
            finish()
            return
        }

        updateLocation(at: currentPointIndex)
        let totalPoints = routePoints.count
        let progress = Double(currentPointIndex) / Double(max(totalPoints - 1, 1))
        onProgress?(currentPointIndex, totalPoints, progress)
    }

    private func finish() {
        let complete = { [weak self] in
            guard let self = self else { return }
            self.timer?.invalidate()
            self.timer = nil
            self.isPaused = false
            self.endBackgroundTask()
            self.locationManager.stopUpdatingLocation()
            self.onFinished?()
        }
        if Thread.isMainThread {
            complete()
        } else {
            DispatchQueue.main.async(execute: complete)
        }
    }

    private func updateLocation(at index: Int) {
        guard index < routePoints.count else { return }
        var wgsCoord = routePoints[index]

        // Human-like realism: tiny random jitter (0.5 - 1.5 meters).
        let latJitter = Double.random(in: -0.00001...0.00001)
        let lngJitter = Double.random(in: -0.00001...0.00001)
        wgsCoord.latitude += latJitter
        wgsCoord.longitude += lngJitter

        let location = CLLocation(
            coordinate: wgsCoord,
            altitude: altitude + Double.random(in: -0.5...0.5),
            horizontalAccuracy: Double.random(in: 3.0...6.0),
            verticalAccuracy: 5,
            timestamp: Date()
        )
        SimulationService.start(location: location)
        onLocation?(wgsCoord)
    }

    // MARK: - Background Task Management

    private func startBackgroundTask() {
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "RouteSimulation") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }
}
