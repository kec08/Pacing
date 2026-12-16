import Foundation

/// 네이버 로그인 콜백 URL(`naverPacing://oauth?...`)을 해석한다.
///
/// 콜백 페이지(`/naver-callback`)는 성공 시 `code`·`state`를, 실패 시 `error`(와 가능하면 `state`)를
/// 앱으로 넘긴다. 요청 때 만든 `state`와 다르면 이전 로그인 요청의 콜백으로 보고 거부한다.
enum NaverOAuthCallback: Equatable {
    case authorized(code: String)
    case cancelled
    case failed(Failure)

    enum Failure: Equatable {
        /// scheme 또는 host가 네이버 로그인 콜백이 아니다.
        case invalidURL
        /// 다른(이전) 로그인 요청의 콜백이다.
        case stateMismatch
        /// 콜백 페이지가 필요한 파라미터를 받지 못했다.
        case missingParameters
        /// 네이버가 돌려준 인증 오류 코드.
        case provider(String)
    }

    static let scheme = "naverpacing"
    static let host = "oauth"

    static func parse(_ url: URL, expectedState: String) -> NaverOAuthCallback {
        guard url.scheme?.lowercased() == scheme,
              url.host?.lowercased() == host,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return .failed(.invalidURL) }

        let items = components.queryItems ?? []
        func value(_ name: String) -> String? {
            guard let value = items.first(where: { $0.name == name })?.value, !value.isEmpty else { return nil }
            return value
        }

        let state = value("state")
        // state가 함께 왔다면 오류 콜백이라도 현재 요청의 것인지 먼저 확인한다.
        if let state, state != expectedState { return .failed(.stateMismatch) }

        if let error = value("error") {
            switch error {
            case "access_denied": return .cancelled
            case "missing_params": return .failed(.missingParameters)
            default: return .failed(.provider(error))
            }
        }

        guard state != nil, let code = value("code") else { return .failed(.missingParameters) }
        return .authorized(code: code)
    }
}
