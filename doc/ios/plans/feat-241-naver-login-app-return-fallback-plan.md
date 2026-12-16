# 네이버 로그인 앱 복귀 실패 보완 계획서 (#241)

## 배경

네이버 로그인은 `ASWebAuthenticationSession`으로 네이버 인증 화면을 열고, 네이버가 Firebase Hosting의 `/naver-callback` 페이지로 리다이렉트하면 페이지가 `naverPacing://oauth?code=...&state=...`로 앱 복귀를 한 번 시도하는 구조다.

### 현재 코드 조사 결과

| 위치 | 확인한 사실 |
|------|-------------|
| `functions/public/naver-callback.html` | `code`·`state`가 있으면 300ms 뒤 URL Scheme 이동을 한 번만 시도한다. 이동이 안 되면 스피너가 계속 돈다. 네이버가 보내는 `error`·`error_description` 파라미터는 읽지 않고, 누락 시 "오류가 발생했습니다" 문구만 표시한다. 사용자가 누를 수 있는 버튼이 없다. |
| `AuthViewModel.signInWithNaver` | 콜백 URL의 `state`를 요청 때 만든 `state`와 비교하지 않는다. 콜백에서 `code`만 꺼내고, 서버에는 앱이 기억한 `state`를 보낸다. |
| `AuthViewModel.signInWithNaver` | `session.start()`의 반환값을 확인하지 않는다. 시작에 실패하면 완료 핸들러가 호출되지 않아 continuation이 재개되지 않고 `isLoading`이 계속 `true`로 남을 수 있다. |
| `AuthViewModel.signInWithNaver` | 취소는 `ASWebAuthenticationSessionErrorDomain` code 1만 조용히 처리한다. 네이버 화면에서 동의를 거부한 경우(`error=access_denied`)는 콜백 페이지에 갇히고, 그 밖의 세션 오류·Cloud Functions 오류는 모두 같은 일반 문구로 표시된다. |
| `LoginView` | `authVM.isLoading` 동안 버튼을 숨겨 중복 탭은 막혀 있다. 오류 문구는 `authVM.errorMessage`로 표시한다. |
| `PacingApp.onOpenURL` | `naverPacing://` URL을 네이버 SDK `receiveAccessToken`에 넘긴다. 진행 중인 `ASWebAuthenticationSession` 밖에서 들어온 `naverPacing://oauth` URL은 로그인 흐름에 연결되지 않는다. |
| `functions/index.js` `naverLogin` | `code`·`state`로 네이버 토큰을 교환한다. 이미 쓴 코드나 만료된 코드는 `unauthenticated` 오류를 돌려준다. |

## 목표

1. 콜백 페이지가 앱 복귀를 시도한 뒤에도 화면에 남아 있으면 "Pacing 앱으로 돌아가기" 버튼과 재시도 안내를 보여준다.
2. 네이버 인증 오류(동의 거부 포함)나 필수 파라미터 누락 시 이유와 다음 행동을 안내한다.
3. 앱에서 사용자 취소와 실제 오류를 구분하고, 어떤 경로로 끝나도 로그인 중 상태가 남지 않게 한다.
4. 중복 콜백과 이전 요청의 콜백을 안전하게 거른다.

## 설계 원칙

- JavaScript는 URL Scheme 이동이 성공했는지 확실히 알 수 없다. 페이지가 "일정 시간 뒤에도 보이면" 버튼을 보여줄 뿐, 실패를 판정했다고 표시하지 않는다.
- 자동 재시도나 앱 쪽 타임아웃은 만들지 않는다. 재시도는 사용자가 버튼을 눌러서 한다. 버튼으로도 안 되면 인증 창을 닫고 앱에서 다시 시작하도록 안내한다.

## 구현 범위

### 1. 콜백 페이지 (`functions/public/naver-callback.html`)

| 상황 | 화면 | 자동 이동 | 버튼 링크 |
|------|------|-----------|-----------|
| `code`·`state` 있음 | "Pacing 앱으로 돌아가는 중이에요" + 스피너 | 300ms 뒤 1회 | 약 2.5초 뒤에도 페이지가 보이면 스피너를 숨기고 버튼과 안내 표시: "앱이 열리지 않았다면 아래 버튼을 눌러주세요. 그래도 안 되면 이 창을 닫고 앱에서 네이버 로그인을 다시 시작해주세요." |
| `error=access_denied` | "네이버 로그인을 취소했어요" | 없음 | `naverPacing://oauth?error=access_denied&state=...` |
| 그 밖의 `error` | "네이버 인증 중 문제가 생겼어요" + 다시 시도 안내 | 없음 | `naverPacing://oauth?error=<코드>&state=...` |
| `code` 또는 `state` 누락 | "로그인 정보가 전달되지 않았어요" + 다시 시도 안내 | 없음 | `naverPacing://oauth?error=missing_params` |

- 페이지가 숨겨지면(`visibilitychange`, `pagehide`) 버튼 표시 타이머를 취소한다.
- 오류 문구는 고정 문자열만 쓰고, 쿼리 값은 HTML로 넣지 않는다(`error_description` 미표시).
- 기존 카드 스타일과 네이버 초록색(#00C73C)을 따른다.

### 2. 콜백 URL 해석 분리 (`Core/Auth/NaverOAuthCallback.swift`, 신규)

콜백 URL과 요청 때 만든 `state`를 받아 결과를 돌려주는 순수 타입을 만든다. 테스트하기 쉽게 `AuthViewModel` 밖에 둔다.

- `.authorized(code:)` — scheme·host가 맞고 `state`가 일치하고 `code`가 있음
- `.cancelled` — `error=access_denied`
- `.failed(.stateMismatch)` — 다른(이전) 요청의 `state`
- `.failed(.missingParameters)` — `error=missing_params` 또는 `code` 없음
- `.failed(.provider(code))` — 그 밖의 네이버 오류
- `.failed(.invalidURL)` — scheme 또는 host가 다름

### 3. `AuthViewModel.signInWithNaver` 보완

- 콜백 처리에 `NaverOAuthCallback`을 사용하고, `state` 불일치 콜백은 서버 호출 없이 거부한다.
- `session.start()`가 `false`면 continuation을 오류로 재개해 로딩이 해제되게 한다.
- 이미 진행 중인 네이버 세션이 있으면 새 요청을 시작하지 않는다.
- 결과별 처리:
  - 인증 창 닫기(`canceledLogin`), 동의 거부(`access_denied`): 오류 문구 없이 로그인 화면으로 복귀
  - 인증 창을 열지 못함: "네이버 로그인 화면을 열지 못했어요. 다시 시도해주세요."
  - `state` 불일치: "이전 로그인 요청의 응답이에요. 네이버 로그인을 다시 시도해주세요."
  - 파라미터 누락·네이버 오류: "네이버 인증 정보를 받지 못했어요. 다시 시도해주세요."
  - Cloud Functions `unauthenticated`(만료·재사용 코드): "네이버 인증이 만료되었어요. 다시 시도해주세요."
- 기존 `defer`로 `isLoading`·`appState.isAuthLoading`을 해제하는 구조는 유지한다.

### 4. 테스트 (`PacingTests`)

`NaverOAuthCallback` 단위 테스트: 정상, `state` 불일치, `code` 누락, `access_denied`, 기타 오류, `missing_params`, 잘못된 scheme·host.

## 중복 콜백·오래된 요청 처리 정리

- `ASWebAuthenticationSession`은 첫 번째 `naverPacing://` 이동에서 완료되고 창을 닫는다. 같은 세션에서 두 번째 콜백은 발생하지 않는다.
- 이전 요청의 콜백 URL이 새 세션에 들어오면 `state` 불일치로 거부한다.
- 같은 인증 코드를 다시 보내면 네이버 토큰 교환이 실패하고 서버가 `unauthenticated`를 돌려준다. 앱은 만료 안내를 표시한다.
- 세션 밖에서 `onOpenURL`로 들어온 `naverPacing://oauth` URL은 지금처럼 로그인 흐름에 쓰지 않는다. 이 경우 사용자는 앱에서 로그인을 다시 시작해야 하며, 콜백 페이지 안내 문구에 이를 적는다.

## 검증

- iOS Simulator Debug 빌드와 `NaverOAuthCallback` 단위 테스트 통과
- 로컬 정적 서버로 콜백 페이지를 열어 정상(복귀 실패 후 버튼 노출), `access_denied`, 기타 오류, 파라미터 누락 화면을 브라우저에서 확인
- `git diff --check`
- 실제 네이버 계정 로그인과 Hosting 배포 후 동작은 개발자 실기기 QA로 남긴다.

## 비범위

- Firebase Hosting 배포(`firebase deploy`)
- 서버 `naverLogin` 함수 변경, 네이버 SDK 앱 간 로그인 전환
- 앱 쪽 자동 재시도·타임아웃
- 다른 소셜 로그인 흐름 변경

## 브랜치 운영

현재 작업 트리는 `feat/234-run-audio-announcements`에 커밋되지 않은 `project.pbxproj` 변경이 있다. 이를 건드리지 않도록 `origin/dev` 기준의 별도 git worktree에서 `feat/241-naver-login-app-return` 브랜치를 만들어 작업한다.

## 예상 작업 순서

1. 콜백 페이지 보완 (커밋 1)
2. `NaverOAuthCallback`과 단위 테스트 (커밋 2)
3. `AuthViewModel` 연결과 오류 구분 (커밋 3)
4. 검증, 이슈 기록, 최종 보고서 (커밋 4)
