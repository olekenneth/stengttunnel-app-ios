//
//  ConsentManager.swift
//  Stengt tunnel
//
//  Collects the ad consent (Google UMP / IAB TCF) and the tracking
//  permission (ATT) before the Google Mobile Ads SDK is started.
//
//  The consent message itself is configured in the AdMob console under
//  "Privacy & messaging". Without a published message no form is shown.
//

import AppTrackingTransparency
import Combine
import GoogleMobileAds
import UIKit
import UserMessagingPlatform

final class ConsentManager: ObservableObject {
    static let shared = ConsentManager()

    /// True when the ads SDK is started and banners may be loaded.
    @Published private(set) var canShowAds = false
    /// True when the user must be offered a way to change the consent (EEA/UK).
    @Published private(set) var privacyOptionsRequired = false

    private let storeManager = StoreManager.shared
    private var isGathering = false
    private var hasGathered = false
    private var adsStarted = false
    private var cancellables = Set<AnyCancellable>()

    private init() {
        // Run the flow when the receipt is validated, and again if a
        // subscription ends while the app is open.
        storeManager.$hasValidated
            .combineLatest(storeManager.$subscriptionActive)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.gatherIfNeeded()
            }
            .store(in: &cancellables)
    }

    /// Safe to call often. Does nothing for subscribers, who see no ads.
    func gatherIfNeeded() {
        guard storeManager.hasValidated, !storeManager.subscriptionActive else { return }
        guard !isGathering else { return }
        guard !hasGathered else {
            continueIfAllowed()
            return
        }
        guard UIApplication.shared.applicationState == .active else { return }

        isGathering = true

        let parameters = UMPRequestParameters()
#if DEBUG
        // Simulators always get the EEA flow. To test on a device, add the
        // identifier the UMP SDK prints in the console to testDeviceIdentifiers.
        let debugSettings = UMPDebugSettings()
        debugSettings.geography = .EEA
        parameters.debugSettings = debugSettings
#endif

        UMPConsentInformation.sharedInstance.requestConsentInfoUpdate(with: parameters) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    print("Consent info update failed: \(error.localizedDescription)")
                    self.finish(updated: false)
                    return
                }
                guard let viewController = self.presentingViewController else {
                    self.finish(updated: false)
                    return
                }
                UMPConsentForm.loadAndPresentIfRequired(from: viewController) { [weak self] error in
                    DispatchQueue.main.async {
                        if let error {
                            print("Consent form failed: \(error.localizedDescription)")
                        }
                        self?.finish(updated: true)
                    }
                }
            }
        }

        // Consent from an earlier session is valid right away.
        continueIfAllowed()
    }

    /// Lets the user change or withdraw the consent.
    func presentPrivacyOptions() {
        guard let viewController = presentingViewController else { return }
        UMPConsentForm.presentPrivacyOptionsForm(from: viewController) { [weak self] error in
            DispatchQueue.main.async {
                if let error {
                    print("Privacy options form failed: \(error.localizedDescription)")
                }
                self?.updatePrivacyOptionsRequired()
            }
        }
    }

    private func finish(updated: Bool) {
        isGathering = false
        if updated {
            hasGathered = true
        }
        updatePrivacyOptionsRequired()
        continueIfAllowed()
    }

    private func updatePrivacyOptionsRequired() {
        privacyOptionsRequired = UMPConsentInformation.sharedInstance.privacyOptionsRequirementStatus == .required
    }

    private func continueIfAllowed() {
        guard UMPConsentInformation.sharedInstance.canRequestAds else { return }
        // Still waiting for the update: this is consent from an earlier session.
        guard !isGathering else {
            startAds()
            return
        }
        requestTrackingIfNeeded { [weak self] in
            self?.startAds()
        }
    }

    /// The ATT prompt comes after the consent form, and only when the user
    /// has not already said no to ad storage there.
    private func requestTrackingIfNeeded(completion: @escaping () -> Void) {
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined,
              !userDeclinedAdStorage,
              UIApplication.shared.applicationState == .active else {
            completion()
            return
        }
        ATTrackingManager.requestTrackingAuthorization { _ in
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    private func startAds() {
        guard !adsStarted else { return }
        adsStarted = true
        GADMobileAds.sharedInstance().start(completionHandler: nil)
        canShowAds = true
    }

    /// TCF purpose 1 is "store and/or access information on a device".
    private var userDeclinedAdStorage: Bool {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: "IABTCF_gdprApplies") == 1 else { return false }
        return defaults.string(forKey: "IABTCF_PurposeConsents")?.first != "1"
    }

    /// The top view controller of the phone window, never the CarPlay scene.
    private var presentingViewController: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        let windows = scenes.flatMap { $0.windows }
        var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
