//
//  LocSimSearchOverlay.swift
//  Andromeda
//
//  Address search overlay displayed at the top of the LocSim map.
//

import SwiftUI
import MapKit

struct LocSimSearchOverlay: View {
    @Binding var searchText: String
    @Binding var searchResults: [MKMapItem]
    let isSearching: Bool
    let onSearch: () -> Void
    let onSelectResult: (MKMapItem) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.gray)
                TextField("Search address...", text: $searchText, onCommit: onSearch)
                    .textFieldStyle(PlainTextFieldStyle())
                    .autocapitalization(.none)
                    .disableAutocorrection(true)

                if isSearching {
                    ProgressView()
                        .scaleEffect(0.8)
                }

                if !searchText.isEmpty {
                    Button(action: {
                        searchText = ""
                        searchResults = []
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.gray)
                    }
                }

                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.subheadline)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(UIColor.systemBackground))
                    .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 4)
            )
            .padding(.horizontal, 12)
            .padding(.top, 8)

            if !searchResults.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(searchResults, id: \.self) { item in
                            Button(action: {
                                onSelectResult(item)
                            }) {
                                HStack {
                                    Image(systemName: "mappin.circle.fill")
                                        .foregroundColor(.red)
                                        .font(.title3)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name ?? String(localized: "Unknown"))
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                            .foregroundColor(.primary)
                                        if let address = item.placemark.title {
                                            Text(address)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                            }
                            Divider()
                                .padding(.leading, 44)
                        }
                    }
                }
                .frame(maxHeight: 250)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(UIColor.systemBackground))
                        .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 3)
                )
                .padding(.horizontal, 12)
                .padding(.top, 4)
            }
        }
    }
}
