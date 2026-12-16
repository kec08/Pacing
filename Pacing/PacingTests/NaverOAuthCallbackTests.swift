import XCTest
@testable import Pacing
import AuthenticationServices
import FirebaseFunctions

@MainActor
final class NaverOAuthCallbackTests: XCTestCase {
    private let state = "currentState"

    private func parse(_ string: String) -> NaverOAuthCallback {
        NaverOAuthCallback.parse(URL(string: string)!, expectedState: state)
    }

    func testMatchingStateWithCodeIsAuthorized() {
        XCTAssertEqual(parse("naverPacing://oauth?code=abc&state=currentState"), .authorized(code: "abc"))
    }

    func testOldRequestStateIsRejected() {
        XCTAssertEqual(parse("naverPacing://oauth?code=abc&state=oldState"), .failed(.stateMismatch))
    }

    func testMissingCodeOrStateIsMissingParameters() {
        XCTAssertEqual(parse("naverPacing://oauth?state=currentState"), .failed(.missingParameters))
        XCTAssertEqual(parse("naverPacing://oauth?code=abc"), .failed(.missingParameters))
        XCTAssertEqual(parse("naverPacing://oauth?code=&state=currentState"), .failed(.missingParameters))
        XCTAssertEqual(parse("naverPacing://oauth?error=missing_params"), .failed(.missingParameters))
    }

    func testAccessDeniedIsCancellation() {
        XCTAssertEqual(parse("naverPacing://oauth?error=access_denied&state=currentState"), .cancelled)
        XCTAssertEqual(parse("naverPacing://oauth?error=access_denied"), .cancelled)
    }

    func testOtherProviderErrorIsFailure() {
        XCTAssertEqual(
            parse("naverPacing://oauth?error=server_error&state=currentState"),
            .failed(.provider("server_error"))
        )
    }

    func testErrorFromOldRequestIsRejected() {
        XCTAssertEqual(parse("naverPacing://oauth?error=server_error&state=oldState"), .failed(.stateMismatch))
    }

    func testClosingAuthSheetShowsNoErrorButOtherSessionErrorsDo() {
        let cancelled = NSError(
            domain: ASWebAuthenticationSessionErrorDomain,
            code: ASWebAuthenticationSessionError.canceledLogin.rawValue
        )
        XCTAssertNil(AuthViewModel.naverSignInErrorMessage(for: cancelled))

        let contextMissing = NSError(
            domain: ASWebAuthenticationSessionErrorDomain,
            code: ASWebAuthenticationSessionError.presentationContextNotProvided.rawValue
        )
        XCTAssertNotNil(AuthViewModel.naverSignInErrorMessage(for: contextMissing))
        XCTAssertNotNil(AuthViewModel.naverSignInErrorMessage(for: NSError(domain: "NaverLogin", code: -3)))
    }

    func testExpiredCodeFromServerShowsExpiredMessage() {
        let expired = NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.unauthenticated.rawValue)
        XCTAssertEqual(
            AuthViewModel.naverSignInErrorMessage(for: expired),
            "네이버 인증이 만료되었어요. 다시 시도해주세요."
        )
    }

    func testStateMismatchHasDedicatedMessage() {
        XCTAssertNotEqual(
            AuthViewModel.naverCallbackErrorMessage(for: .stateMismatch),
            AuthViewModel.naverCallbackErrorMessage(for: .missingParameters)
        )
    }

    func testOtherSchemeOrHostIsInvalid() {
        XCTAssertEqual(parse("otherApp://oauth?code=abc&state=currentState"), .failed(.invalidURL))
        XCTAssertEqual(parse("naverPacing://thirdPartyLoginResult?code=abc&state=currentState"), .failed(.invalidURL))
    }
}
