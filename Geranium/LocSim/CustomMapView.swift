//
//  CustomMapView.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI
import MapKit

struct CustomMapView: UIViewRepresentable {
    @Binding var tappedCoordinate: EquatableCoordinate?
    @Binding var moveToRegion: MKCoordinateRegion?
    var routePolyline: MKPolyline?
    var allRoutePolylines: [MKPolyline]
    var selectedRouteIndex: Int
    var movingPosition: CLLocationCoordinate2D?
    var polylineVersion: Int = 0
    var onUserLocationUpdate: ((CLLocationCoordinate2D) -> Void)? = nil

    init(tappedCoordinate: Binding<EquatableCoordinate?>,
         moveToRegion: Binding<MKCoordinateRegion?>,
         routePolyline: MKPolyline? = nil,
         allRoutePolylines: [MKPolyline] = [],
         selectedRouteIndex: Int = 0,
         movingPosition: CLLocationCoordinate2D? = nil,
         polylineVersion: Int = 0,
         onUserLocationUpdate: ((CLLocationCoordinate2D) -> Void)? = nil) {
        self._tappedCoordinate = tappedCoordinate
        self._moveToRegion = moveToRegion
        self.routePolyline = routePolyline
        self.allRoutePolylines = allRoutePolylines
        self.selectedRouteIndex = selectedRouteIndex
        self.movingPosition = movingPosition
        self.polylineVersion = polylineVersion
        self.onUserLocationUpdate = onUserLocationUpdate
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.layer.cornerRadius = 15
        mapView.layer.masksToBounds = true

        let tapRecognizer = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        mapView.addGestureRecognizer(tapRecognizer)
        return mapView
    }

    func updateUIView(_ uiView: MKMapView, context: Context) {
        // Move to region if requested
        if let region = moveToRegion {
            uiView.setRegion(region, animated: true)
            DispatchQueue.main.async {
                self.moveToRegion = nil
            }
        }
        
        // Update route polylines
        let existingOverlays = uiView.overlays
        let versionChanged = context.coordinator.lastPolylineVersion != polylineVersion

        if !allRoutePolylines.isEmpty {
            let currentOverlayCount = existingOverlays.filter { $0 is MKPolyline }.count

            if versionChanged || currentOverlayCount != allRoutePolylines.count || context.coordinator.selectedIndex != selectedRouteIndex {
                uiView.removeOverlays(existingOverlays.filter { $0 is MKPolyline })

                for (idx, polyline) in allRoutePolylines.enumerated() {
                    if idx != selectedRouteIndex {
                        uiView.addOverlay(polyline, level: .aboveRoads)
                    }
                }

                if selectedRouteIndex < allRoutePolylines.count {
                    uiView.addOverlay(allRoutePolylines[selectedRouteIndex], level: .aboveRoads)
                }

                context.coordinator.currentPolylines = allRoutePolylines
                context.coordinator.selectedIndex = selectedRouteIndex
                context.coordinator.lastPolylineVersion = polylineVersion
            }
        } else if let polyline = routePolyline {
            let hasExisting = existingOverlays.contains(where: { $0 is MKPolyline })
            if versionChanged || !hasExisting {
                uiView.removeOverlays(existingOverlays.filter { $0 is MKPolyline })
                uiView.addOverlay(polyline, level: .aboveRoads)
                context.coordinator.currentPolylines = [polyline]
                context.coordinator.selectedIndex = 0
                context.coordinator.lastPolylineVersion = polylineVersion
            }
        } else {
            if !existingOverlays.isEmpty || versionChanged {
                uiView.removeOverlays(existingOverlays.filter { $0 is MKPolyline })
            }
            context.coordinator.currentPolylines = []
            context.coordinator.lastPolylineVersion = polylineVersion
        }

        // Update route start/end endpoint markers for currently selected route
        let displayedPolyline: MKPolyline? = !allRoutePolylines.isEmpty
            ? (selectedRouteIndex < allRoutePolylines.count ? allRoutePolylines[selectedRouteIndex] : allRoutePolylines.first)
            : routePolyline

        if let polyline = displayedPolyline, polyline.pointCount >= 2 {
            let pts = polyline.points()
            let startCoord = pts[0].coordinate
            let endCoord = pts[polyline.pointCount - 1].coordinate

            if let startAnn = context.coordinator.startAnnotation {
                if startAnn.coordinate.latitude != startCoord.latitude || startAnn.coordinate.longitude != startCoord.longitude {
                    startAnn.coordinate = startCoord
                }
            } else {
                let ann = RouteEndpointAnnotation(kind: .start, coordinate: startCoord)
                uiView.addAnnotation(ann)
                context.coordinator.startAnnotation = ann
            }

            if let endAnn = context.coordinator.endAnnotation {
                if endAnn.coordinate.latitude != endCoord.latitude || endAnn.coordinate.longitude != endCoord.longitude {
                    endAnn.coordinate = endCoord
                }
            } else {
                let ann = RouteEndpointAnnotation(kind: .end, coordinate: endCoord)
                uiView.addAnnotation(ann)
                context.coordinator.endAnnotation = ann
            }
        } else {
            if let startAnn = context.coordinator.startAnnotation {
                uiView.removeAnnotation(startAnn)
                context.coordinator.startAnnotation = nil
            }
            if let endAnn = context.coordinator.endAnnotation {
                uiView.removeAnnotation(endAnn)
                context.coordinator.endAnnotation = nil
            }
        }
        
        // Update moving position annotation
        if let position = movingPosition {
            if let movingAnnotation = context.coordinator.movingAnnotation {
                UIView.animate(withDuration: 0.8) {
                    movingAnnotation.coordinate = position
                }
            } else {
                let annotation = MovingAnnotation()
                annotation.coordinate = position
                annotation.title = "Current Position"
                uiView.addAnnotation(annotation)
                context.coordinator.movingAnnotation = annotation
            }
        } else {
            if let movingAnnotation = context.coordinator.movingAnnotation {
                uiView.removeAnnotation(movingAnnotation)
                context.coordinator.movingAnnotation = nil
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, MKMapViewDelegate {
        var parent: CustomMapView
        var currentPolylines: [MKPolyline] = []
        var selectedIndex: Int = 0
        var lastPolylineVersion: Int = -1
        var movingAnnotation: MovingAnnotation? = nil
        var startAnnotation: RouteEndpointAnnotation? = nil
        var endAnnotation: RouteEndpointAnnotation? = nil

        init(_ parent: CustomMapView) {
            self.parent = parent
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            let mapView = gesture.view as! MKMapView
            let touchPoint = gesture.location(in: mapView)
            let coordinate = mapView.convert(touchPoint, toCoordinateFrom: mapView)
            parent.tappedCoordinate = EquatableCoordinate(coordinate: coordinate)
        }

        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            guard let location = userLocation.location else { return }
            let coord = location.coordinate
            guard CLLocationCoordinate2DIsValid(coord),
                  (coord.latitude != 0 || coord.longitude != 0) else { return }
            parent.onUserLocationUpdate?(coord)
        }
        
        // MARK: - Route colors
        private let routeColors: [UIColor] = [
            .systemBlue,
            .systemOrange, 
            .systemPurple,
            .systemPink
        ]
        
        // MARK: - MKMapViewDelegate
        
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                
                // Find index of this polyline
                if let idx = currentPolylines.firstIndex(where: { $0 === polyline }) {
                    if idx == selectedIndex {
                        // Selected route: solid, thick, bright
                        renderer.strokeColor = routeColors[idx % routeColors.count]
                        renderer.lineWidth = 6
                        renderer.alpha = 1.0
                    } else {
                        // Alternative route: thinner, semi-transparent, dashed
                        renderer.strokeColor = routeColors[idx % routeColors.count]
                        renderer.lineWidth = 4
                        renderer.alpha = 0.4
                        renderer.lineDashPattern = [8, 6]
                    }
                } else {
                    // Default style
                    renderer.strokeColor = .systemBlue
                    renderer.lineWidth = 5
                    renderer.alpha = 0.8
                }
                
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
        
        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }
            
            if annotation is MovingAnnotation {
                let identifier = "MovingPosition"
                var view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                if view == nil {
                    view = MKAnnotationView(annotation: annotation, reuseIdentifier: identifier)
                    view?.canShowCallout = false
                    
                    let dotSize: CGFloat = 20
                    let outerSize: CGFloat = 30
                    
                    let containerView = UIView(frame: CGRect(x: 0, y: 0, width: outerSize, height: outerSize))
                    
                    let outerCircle = UIView(frame: CGRect(x: 0, y: 0, width: outerSize, height: outerSize))
                    outerCircle.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.3)
                    outerCircle.layer.cornerRadius = outerSize / 2
                    containerView.addSubview(outerCircle)
                    
                    let innerCircle = UIView(frame: CGRect(
                        x: (outerSize - dotSize) / 2,
                        y: (outerSize - dotSize) / 2,
                        width: dotSize,
                        height: dotSize
                    ))
                    innerCircle.backgroundColor = UIColor.systemBlue
                    innerCircle.layer.cornerRadius = dotSize / 2
                    innerCircle.layer.borderWidth = 3
                    innerCircle.layer.borderColor = UIColor.white.cgColor
                    innerCircle.layer.shadowColor = UIColor.black.cgColor
                    innerCircle.layer.shadowOffset = CGSize(width: 0, height: 1)
                    innerCircle.layer.shadowRadius = 3
                    innerCircle.layer.shadowOpacity = 0.3
                    containerView.addSubview(innerCircle)
                    
                    let pulseAnimation = CABasicAnimation(keyPath: "transform.scale")
                    pulseAnimation.duration = 1.5
                    pulseAnimation.fromValue = 1.0
                    pulseAnimation.toValue = 1.5
                    pulseAnimation.autoreverses = true
                    pulseAnimation.repeatCount = .infinity
                    outerCircle.layer.add(pulseAnimation, forKey: "pulse")
                    
                    let fadeAnimation = CABasicAnimation(keyPath: "opacity")
                    fadeAnimation.duration = 1.5
                    fadeAnimation.fromValue = 0.5
                    fadeAnimation.toValue = 0.1
                    fadeAnimation.autoreverses = true
                    fadeAnimation.repeatCount = .infinity
                    outerCircle.layer.add(fadeAnimation, forKey: "fade")
                    
                    view?.addSubview(containerView)
                    view?.frame = containerView.frame
                    view?.centerOffset = CGPoint(x: 0, y: 0)
                } else {
                    view?.annotation = annotation
                }
                return view
            }
            
            if let endpoint = annotation as? RouteEndpointAnnotation {
                let id = "RouteEndpoint"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                    ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: id)
                view.annotation = annotation
                view.canShowCallout = true
                view.displayPriority = .required
                if endpoint.kind == .start {
                    view.markerTintColor = .systemGreen
                    view.glyphImage = UIImage(systemName: "flag.fill")
                } else {
                    view.markerTintColor = .systemRed
                    view.glyphImage = UIImage(systemName: "flag.checkered") ?? UIImage(systemName: "flag.fill")
                }
                return view
            }

            return nil
        }
    }
}

class MovingAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D = CLLocationCoordinate2D()
    var title: String?
}

class RouteEndpointAnnotation: NSObject, MKAnnotation {
    enum Kind {
        case start
        case end
    }

    let kind: Kind
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var title: String?

    init(kind: Kind, coordinate: CLLocationCoordinate2D) {
        self.kind = kind
        self.coordinate = coordinate
        self.title = kind == .start ? String(localized: "Start Point") : String(localized: "Destination")
    }
}
