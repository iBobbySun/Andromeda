//
//  BookMarkSlider.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI
import AlertKit
import CoreLocation
import AndromedaCore

struct Bookmark: Identifiable {
    var id = UUID()
    var name: String
    var lat: Double
    var long: Double
}

struct BookMarkSlider: View {
    @Environment(\.dismiss) var dismiss
    @Binding var lat: Double
    @Binding var long: Double
    /// Optional parent hook so selecting a bookmark uses the same simulation
    /// entry point as map taps and favorites (and stops conflicting playback).
    var onSelect: ((Double, Double) -> Void)? = nil
    @State private var name = ""
    @State private var result: Bool = false
    @AppStorage("isMika") var isMika: Bool = false
    @State private var bookmarks: [Bookmark] = BookMarkSlider.loadBookmarks()

    var body: some View {
        NavigationView {
            List {
                ForEach(bookmarks) { bookmark in
                    Button(action: {
                        close()
                        lat = bookmark.lat
                        long = bookmark.long
                        if let onSelect = onSelect {
                            onSelect(bookmark.lat, bookmark.long)
                        } else {
                            SimulationService.start(location: CLLocation(coordinate: CLLocationCoordinate2D(latitude: bookmark.lat, longitude: bookmark.long), altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: Date()))
                            AlertKitAPI.present(
                                title: String(localized: "Started!"),
                                icon: .done,
                                style: .iOS17AppleMusic,
                                haptic: .success
                            )
                        }
                    }) {
                        VStack(alignment: .leading) {
                            Text("\(bookmark.name)")
                                .font(.headline)
                                .foregroundColor(.primary)
                            Text("Latitude: \(bookmark.lat) Longitude: \(bookmark.long)")
                                .font(.subheadline)
                                .foregroundColor(.gray)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .onDelete(perform: deleteBookmark)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text("Bookmarks")
                        .font(.title2)
                        .bold()
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        if lat != 0.00 && long != 0.00 {
                            UIApplication.shared.TextFieldAlert(
                                title: String(localized: "Enter bookmark name"),
                                textFieldPlaceHolder: String(localized: "Example...")
                            ) { enteredText, _ in
                                let bookmarkName = enteredText ?? "Unknown"
                                let added = FavoriteStore.shared.add(FavoritePlace(name: bookmarkName, latitude: lat, longitude: long))
                                result = added
                                if added {
                                    successVibrate()
                                }
                                bookmarks = BookMarkSlider.loadBookmarks()
                            }

                        } else {
                            UIApplication.shared.confirmAlert(title: "Your position is set to 0", body: "Are you sure you want to continue? This might be a mistake; try picking somewhere on the map", onOK: {
                                UIApplication.shared.TextFieldAlert(title: "Enter bookmark name", textFieldPlaceHolder: "Example...", completion: { enteredText, _ in
                                    let added = FavoriteStore.shared.add(FavoritePlace(name: enteredText ?? "Unknown", latitude: lat, longitude: long))
                                    result = added
                                    if added {
                                        successVibrate()
                                        AlertKitAPI.present(
                                            title: "Added !",
                                            icon: .done,
                                            style: .iOS17AppleMusic,
                                            haptic: .success
                                        )
                                    }
                                    bookmarks = BookMarkSlider.loadBookmarks()
                                })
                            }, noCancel: false)
                        }
                    }) {
                        Image(systemName: "plus")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                    }
                }
            }
            .overlay(
                    Group {
                        if bookmarks.isEmpty {
                            VStack {
                                Text("No bookmarks saved.")
                                    .foregroundColor(.secondary)
                                    .font(.title)
                                    .padding()
                                    .multilineTextAlignment(.center)
                                Text("To add a bookmark, select a custom location then tap the + button.")
                                    .foregroundColor(.secondary)
                                    .font(.footnote)
                                    .multilineTextAlignment(.center)
                            }
                        }
                    }
                    , alignment: .center
                )
            .onAppear {
                if isThereAnyMika(), !isMika {
                    UIApplication.shared.confirmAlert(title:"Mika's LocSim bookmarks/records detected.", body: "Do you want to import them ?", onOK: {
                        importMika()
                        bookmarks = BookMarkSlider.loadBookmarks()
                        isMika.toggle()
                    }, noCancel: false, yes: true)
                }
            }
        }
    }

    private func deleteBookmark(at offsets: IndexSet) {
        bookmarks.remove(atOffsets: offsets)
        FavoriteStore.shared.replaceAll(bookmarks.map {
            FavoritePlace(name: $0.name, latitude: $0.lat, longitude: $0.long)
        })
        AlertKitAPI.present(
            title: String(localized: "Deleted!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }
    private static func loadBookmarks() -> [Bookmark] {
        FavoriteStore.shared.load().map {
            Bookmark(name: $0.name, lat: $0.latitude, long: $0.longitude)
        }
    }
    
    func close() {
        dismiss()
    }
}
