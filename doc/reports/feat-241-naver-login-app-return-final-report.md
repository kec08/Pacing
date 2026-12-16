# 네이버 로그인 앱 복귀 실패 보완 최종 개발 보고서

> **완료일**: 2026-12-16  
> **관련 이슈**: #241  
> **PR**: draft PR (머지 전 실기기 QA 필요)  
> **브랜치**: `feat/241-naver-login-app-return`

---

## 구현 요약

네이버 로그인 콜백 페이지가 앱 복귀를 시도한 뒤에도 화면에 남아 있으면, 사용자가 직접 앱으로 돌아갈 수 있는 버튼과 재시도 안내를 보여준다. 네이버 오류와 파라미터 누락도 상황별로 안내한다. 앱은 콜백 `state`를 검증해 이전 요청의 응답을 거부하고, 사용자 취소와 실제 오류를 구분한다. 인증 세션 시작에 실패해도 로그인 중 상태가 남지 않는다.

## 구현된 기능 목록

- [x] 콜백 페이지: 자동 복귀 1회 시도 후 약 2.5초 뒤에도 페이지가 보이면 "Pacing 앱으로 돌아가기" 버튼과 안내 표시
- [x] 콜백 페이지: 페이지가 가려진 동안 시간이 지났다면, 다시 보일 때 버튼 표시
- [x] 콜백 페이지: 동의 거부(`access_denied`), 기타 네이버 오류, `code`·`state` 누락별 안내와 앱 복귀 버튼
- [x] 콜백 페이지: 쿼리 값을 HTML로 넣지 않음(`error_description` 미표시, 고정 문구만 `textContent`로 표시)
- [x] `NaverOAuthCallback`: 콜백 URL 해석, `state` 검증, 결과 분류
- [x] `AuthViewModel`: `session.start()` 실패 처리, 중복 시작 방지, 시작 시 이전 오류 문구 초기화
- [x] `AuthViewModel`: 취소(창 닫기·동의 거부)는 문구 없이 복귀, 세션 오류·`state` 불일치·파라미터 누락·만료 코드는 상황별 문구
- [x] 단위 테스트 10개 (`NaverOAuthCallbackTests`)

## 계획서 대비 변경 사항

| 항목 | 계획 | 실제 구현 | 사유 |
|------|------|-----------|------|
| 버튼 표시 조건 | 페이지가 가려지면(`visibilitychange`, `pagehide`) 타이머 취소 | 타이머는 유지하고, 다시 보일 때 버튼 표시 | 페이지가 가려졌다고 앱 복귀가 성공한 것은 아니다. QA에서 버튼이 영영 안 나오는 문제를 확인했다(이슈 문서 참고). |
| 단위 테스트 위치 | `PacingTests` | 별도 파일 `PacingTests/NaverOAuthCallbackTests.swift` | 기존 `PacingTests.swift`가 900줄을 넘어 분리했다. 프로젝트 기본 격리가 MainActor라 테스트 클래스에 `@MainActor`를 붙였다. |
| 오류 문구 매핑 | `AuthViewModel` 내부 처리 | `naverCallbackErrorMessage`, `naverSignInErrorMessage` 정적 함수로 분리 | 취소/오류 구분을 단위 테스트로 검증하기 위해 |

## QA 결과

| 완료 기준 | 결과 |
|-----------|------|
| 콜백 정상 파라미터: 스피너 후 복귀 버튼 표시, 링크 `naverPacing://oauth?code=…&state=…` | ✅ 로컬 서버 + 브라우저(데스크톱·모바일 375px) |
| `error=access_denied`: 취소 안내, 링크 `naverPacing://oauth?error=access_denied&state=…` | ✅ |
| 기타 `error`: 오류 안내(빨간 제목), 링크에 오류 코드 전달 | ✅ |
| `code` 또는 `state` 누락, 파라미터 없음: 누락 안내, 링크 `error=missing_params` | ✅ |
| `error_description`에 HTML 주입 시 실행·표시되지 않음 | ✅ |
| `NaverOAuthCallbackTests` 10개 | ✅ 10/10 통과 (iPhone 16 Pro, iOS 26 시뮬레이터) |
| iOS Simulator Debug 빌드 | ✅ 성공, 변경 파일 신규 경고 없음 |
| `PacingTests` 전체 | ⚠️ 61 통과 / 8 실패 — 아래 "기존 테스트 실패" 참고 |
| `git diff --check` | ✅ |
| 실제 네이버 계정 로그인, ASWebAuthenticationSession 안에서의 복귀 버튼 동작 | ⏳ 개발자 실기기 QA 필요 |

### 기존 테스트 실패

브랜치 전체 실행에서 고도 계산 테스트 6개와 오디오 테스트 2개(`testMeloModelSynthesizesOfflineAudio`, `testResetKeepsFinishBriefingPlaying`, 테스트 중 크래시)가 실패했다. 이번 변경은 인증 파일과 콜백 페이지만 수정했다.

같은 시뮬레이터에서 `origin/dev`(ef9514d)를 detached worktree로 받아 `PacingTests`를 실행했다. 51개 통과, 8개 실패로 **같은 8개 테스트가 실패**했다. 이번 변경 전부터 있던 실패로 판단한다(브랜치는 네이버 테스트 10개가 추가되어 61개 통과).

## 발견된 이슈

| 이슈 | 심각도 | 상태 |
|------|--------|------|
| 콜백 페이지가 가려진 상태에서 복귀 버튼이 영영 표시되지 않음 (`doc/ios/issues/issue-241-naver-callback-fallback-hidden-page.md`) | Minor | 해결 완료 |

## 알려진 제한사항

- 콜백 페이지는 URL Scheme 이동 성공 여부를 판별하지 않는다. 약 2.5초 뒤에도 페이지가 보이면 버튼을 보여줄 뿐이다. 앱이 정상적으로 열렸는데 버튼이 잠깐 보이는 경우도 있을 수 있다.
- 자동 재시도와 앱 쪽 타임아웃은 구현하지 않았다. 재시도는 사용자가 버튼을 누르거나 인증 창을 닫고 다시 시작해야 한다.
- 진행 중인 `ASWebAuthenticationSession` 밖에서 열린 콜백 페이지(예: 링크를 Safari에서 직접 연 경우)의 버튼은 앱을 열 뿐 로그인을 완료하지 않는다. 안내 문구로 "앱에서 다시 시작"을 알린다.
- 콜백 페이지 변경은 Firebase Hosting에 배포해야 실제로 반영된다. 이번 작업에서는 배포하지 않았다.
- 이미 사용한 인증 코드의 재전송은 앱에서 막지 않는다. 서버 토큰 교환 실패(`unauthenticated`)를 받아 만료 안내로 처리한다.

## 다음 단계 / 후속 작업

- 개발자 실기기 QA: 정상 로그인, 인증 창 닫기, 네이버 동의 화면에서 취소, 복귀 버튼으로 재시도
- QA 통과 후 `firebase deploy --only hosting`으로 콜백 페이지 배포
- 기존 고도·오디오 테스트 실패 원인 별도 확인

---

> **개발자 검토 의견**:  
> 최종 승인:  승인 ✅ / 재작업 🔄
