//
//  AppCoordinator.swift
//  drawwer-desktop
//
//  Created by Miraga Aliyev on 19.04.26.
//


import SwiftUI
import Combine

@objc class AppCoordinator: NSObject, ObservableObject {
    var appDelegate: AppDelegate?

    @objc func togglePanel() {
        appDelegate?.togglePanel()
    }

    func openSettings() {
        appDelegate?.handleOpenSettings()
    }

    func applyAppearance(scheme: String) {
        appDelegate?.applyAppearance(scheme: scheme)
    }
    
    func makePanelKey() {
        appDelegate?.makeKeyPanel()
    }
    
    func resignPanelKey() {
        appDelegate?.resignKeyPanel()
    }

    func applySpacesBehavior(showOnAllSpaces: Bool) {
        appDelegate?.applySpacesBehavior(showOnAllSpaces: showOnAllSpaces)
    }
}
