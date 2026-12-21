//
//  PlacePicker.swift
//  Andromeda
//
//  Reusable place picker UI backed by PlaceInputModel. Shows search results,
//  manual coordinate entry with CRS selection and the current selection.
//

import CoreLocation
import MapKit
import SwiftUI
import UIKit
import AndromedaCore

struct PlacePicker: View {
    let title: String
    let icon: String
    let tint: Color
    let defaultName: String
    @ObservedObject var model: PlaceInputModel
    let onPickFavorite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(tint)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(action: onPickFavorite) {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                        Text("Favorites")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.orange.opacity(0.15)))
                    .foregroundColor(.orange)
                }
                .buttonStyle(.borderless)
            }

            HStack {
                TextField("Search address or paste lat, lon...", text: $model.query, onCommit: {
                    model.search()
                })
                .autocapitalization(.none)
                .disableAutocorrection(true)
                if model.isSearching {
                    ProgressView()
                        .scaleEffect(0.8)
                } else {
                    Button {
                        model.search()
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                }
            }

            if !model.results.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.results.prefix(5).enumerated()), id: \.offset) { idx, item in
                        Button {
                            model.select(mapItem: item, defaultName: defaultName)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name ?? String(localized: "Unknown"))
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                                if let address = item.placemark.title {
                                    Text(address)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderless)

                        if idx < min(model.results.count, 5) - 1 {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(UIColor.tertiarySystemBackground))
                )
            }

            DisclosureGroup("Manual Coordinates", isExpanded: $model.showManual) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Latitude", text: $model.manualLat)
                            .keyboardType(.numbersAndPunctuation)
                        Divider()
                        TextField("Longitude", text: $model.manualLon)
                            .keyboardType(.numbersAndPunctuation)
                    }
                    Picker("Coordinate System", selection: $model.manualCRS) {
                        ForEach(CoordinateSystem.allCases) { system in
                            Text(system.shortName).tag(system)
                        }
                    }
                    .pickerStyle(.segmented)
                    Button {
                        model.applyManualCoordinate()
                    } label: {
                        Label("Apply Coordinates", systemImage: "arrow.down.circle")
                            .font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.top, 4)
            }
            .font(.caption)
            .foregroundColor(.secondary)

            if let coord = model.coordinate {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(.green)
                    if !model.name.isEmpty {
                        Text(model.name)
                            .font(.caption.weight(.medium))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(String(format: "%.5f, %.5f", coord.latitude, coord.longitude))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            } else {
                Text("Not selected")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding(.vertical, 4)
    }
}
