//
//  PlaceSheet.swift
//  Stengt tunnel
//
//  Choose where a route starts or ends.
//

import MapKit
import SwiftUI

struct PlaceSheet: View {
    var title: LocalizedStringKey
    /// In the search field, which hides the title.
    var prompt: LocalizedStringKey
    /// The start can be the user's own position.
    var allowsPosition: Bool
    /// Nil is the user's own position.
    var choose: (Place?) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = PlaceSearch()
    @State private var text = DebugLaunch.placeSearch ?? ""
    @State private var isSearching = true
    @State private var isLookingUp = false
    @State private var notFound = false

    var body: some View {
        NavigationStack {
            List {
                if allowsPosition {
                    Button {
                        choose(nil)
                        dismiss()
                    } label: {
                        Label("My position", systemImage: "location.fill")
                            .font(.headline)
                            .foregroundStyle(Theme.link)
                    }
                    .listRowBackground(Theme.surface)
                }
                ForEach(search.suggestions, id: \.self) { suggestion in
                    Button {
                        pick(suggestion)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: suggestion.title)
                                .font(.headline)
                                .foregroundStyle(Theme.text)
                            if !suggestion.subtitle.isEmpty {
                                Text(verbatim: suggestion.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .listRowBackground(Theme.surface)
                }
                if !text.isEmpty && search.answered && search.suggestions.isEmpty {
                    Group {
                        if search.failed {
                            Text("Could not search for places. Check the connection and try again.")
                        } else {
                            Text("No result")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .disabled(isLookingUp)
            .overlay {
                if isLookingUp {
                    ProgressView()
                }
            }
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, isPresented: $isSearching,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text(prompt))
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .onChange(of: text, initial: true) { _, text in
                search.search(text)
            }
            .alert("Could not find the place", isPresented: $notFound) {
                Button("OK", role: .cancel) {}
            }
        }
        .tint(Theme.link)
    }

    private func pick(_ suggestion: MKLocalSearchCompletion) {
        isLookingUp = true
        Task {
            let place = await search.place(suggestion)
            isLookingUp = false
            if let place {
                choose(place)
                dismiss()
            } else {
                notFound = true
            }
        }
    }
}
