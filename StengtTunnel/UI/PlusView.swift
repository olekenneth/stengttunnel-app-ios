//
//  PlusView.swift
//  Stengt tunnel
//
//  Stengt tunnel+: what it gives, and the purchase.
//

import SwiftUI

struct PlusView: View {
    @ObservedObject private var plus = PlusStore.shared
    @ObservedObject private var consent = ConsentManager.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header

                VStack(alignment: .leading, spacing: 16) {
                    benefit("No ads", "No ads anywhere in the app.")
                    benefit("All your tunnels at once", "Save as many tunnels as you like and see the status of all of them. Without Stengt tunnel+ you can have one.")
                    benefit("See what is closed now", "The list of closed tunnels, the status in the search and on the map.")
                }
                .card()

                purchase

                Button("Restore purchase") {
                    Task { await plus.restore() }
                }
                .font(.body.weight(.semibold))

                if consent.privacyOptionsRequired {
                    Button("Ad privacy choices") {
                        consent.presentPrivacyOptions()
                    }
                    .font(.body.weight(.semibold))
                }

                Text("The status of each tunnel is free, and stays free, on the tunnel's own screen.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)

                Text("By using this app, you agree to the [Apple Standard End User License Agreement](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) and Stengt tunnels [privacy policy](https://stengttunnel.no/personvern).")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(16)
        }
        .background(Theme.background)
        .tint(Theme.link)
        .alert("The purchase failed", isPresented: Binding(get: { plus.errorMessage != nil }, set: { if !$0 { plus.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: plus.errorMessage ?? "")
        }
        .task {
            await plus.loadProduct()
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image("App")
                .resizable()
                .scaledToFit()
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                .accessibilityHidden(true)
            Text(verbatim: "Stengt tunnel+")
                .font(.system(size: 34, weight: .heavy))
                .foregroundStyle(Theme.onSky)
            if plus.isActive {
                Text("Thank you for subscribing to Stengt tunnel+")
                    .font(.headline)
                    .foregroundStyle(Theme.onSky)
                    .multilineTextAlignment(.center)
            } else {
                Text("No ads, and all your tunnels at once.")
                    .font(.headline)
                    .foregroundStyle(Theme.onSkyMuted)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(Theme.sky, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private func benefit(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.tint(.open))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var purchase: some View {
        if !plus.isActive {
            Button {
                Task { await plus.purchase() }
            } label: {
                Group {
                    if plus.isPurchasing {
                        ProgressView()
                            .tint(.white)
                    } else if let price = plus.priceText {
                        Text(verbatim: price)
                    } else {
                        Text("Get Stengt tunnel+")
                    }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Theme.link, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(plus.product == nil || plus.isPurchasing)
            .opacity(plus.product == nil ? 0.6 : 1)

            Text("The subscription renews automatically until you cancel it in your App Store account.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
    }
}

/// Stengt tunnel+ as a sheet, from the places where something is held back.
struct PlusSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var plus = PlusStore.shared

    var body: some View {
        NavigationStack {
            PlusView()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
        }
        .onChange(of: plus.isActive) { _, active in
            if active {
                dismiss()
            }
        }
    }
}

#Preview {
    PlusView()
}
