// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

@MainActor
final class ExternalClaimIdentityTests: XCTestCase {
    func testOnlyListedAppIdentitiesAreRecognized() {
        let agentScreenIdentifiers = ["works.summitcode.omnispacewm"]
        XCTAssertFalse(ClaimProviderIdentity.isRecognized(nil))
        XCTAssertFalse(ClaimProviderIdentity.isRecognized("com.barut.OmniWM"))
        XCTAssertFalse(ClaimProviderIdentity.isRecognized("com.barut.OmniWM.dev"))
        for identifier in agentScreenIdentifiers {
            XCTAssertTrue(ClaimProviderIdentity.isRecognized(identifier))
            XCTAssertFalse(ClaimProviderIdentity.isRecognized(identifier + ".helper"))
            XCTAssertFalse(ClaimProviderIdentity.isRecognized(identifier.uppercased()))
            XCTAssertFalse(ClaimProviderIdentity.isRecognized(String(identifier.dropLast())))
        }
    }

    func testProcessWithoutAppIdentityKeepsTheChoiceAndExplainsWhy() throws {
        guard !ClaimProviderIdentity.isCurrentProcessRecognized else {
            return XCTFail("The test host must not carry an OmniSpaceWM app identity")
        }
        let fixture = try NiriInitialPlacementFixture()
        defer { fixture.stop() }
        let controller = fixture.controller
        let lifecycle = controller.serviceLifecycleManager
        controller.hasStartedServices = true
        defer { controller.hasStartedServices = false }

        controller.settings.externalClaimsEnabled = true
        lifecycle.updateExternalClaims()
        XCTAssertTrue(controller.settings.externalClaimsEnabled)
        XCTAssertNil(lifecycle.claimsTransition)
        XCTAssertNil(lifecycle.externalClaims)
        XCTAssertNil(controller.axEventHandler.externalAdmission)
        XCTAssertEqual(controller.externalClaimsStatus, ClaimProviderIdentity.missingStatus)

        controller.settings.externalClaimsEnabled = false
        lifecycle.updateExternalClaims()
        XCTAssertNil(lifecycle.claimsTransition)
        XCTAssertNil(lifecycle.externalClaims)
        XCTAssertNil(controller.externalClaimsStatus)
    }

    func testDisablingLeavesAnUnrelatedStatusInPlace() throws {
        let fixture = try NiriInitialPlacementFixture()
        defer { fixture.stop() }
        let controller = fixture.controller
        let unrelated = ClaimProviderIdentity.missingStatus + " (other)"
        XCTAssertFalse(controller.settings.externalClaimsEnabled)
        controller.externalClaimsStatus = unrelated

        controller.serviceLifecycleManager.updateExternalClaims()
        XCTAssertNil(controller.serviceLifecycleManager.claimsTransition)
        XCTAssertEqual(controller.externalClaimsStatus, unrelated)
    }
}
