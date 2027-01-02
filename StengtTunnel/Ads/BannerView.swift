//
//  BannerView.swift
//  Stengt tunnel
//
//  An AdMob banner of a fixed size. Only shown without Stengt tunnel+, and
//  only after ConsentManager has started the ads SDK.
//

import GoogleMobileAds
import SwiftUI

struct BannerView: UIViewControllerRepresentable {
    var adSize = GADAdSizeMediumRectangle

    private let adUnitID = "ca-app-pub-8133897183984535/3599635240"

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        let banner = GADBannerView(adSize: adSize)
        banner.adUnitID = adUnitID
        banner.rootViewController = controller
        controller.view.addSubview(banner)
        banner.load(GADRequest())
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
    }
}

/// The banner with its frame, or nothing when ads are not to be shown.
struct AdSlot: View {
    enum Size {
        case rectangle, banner
    }

    var size: Size = .rectangle

    @ObservedObject private var plus = PlusStore.shared
    @ObservedObject private var consent = ConsentManager.shared

    var body: some View {
        if !plus.isActive && consent.canShowAds {
            let adSize = size == .rectangle ? GADAdSizeMediumRectangle : GADAdSizeBanner
            BannerView(adSize: adSize)
                .frame(width: adSize.size.width, height: adSize.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: .infinity)
        }
    }
}
