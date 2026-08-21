# RepoBell

RepoBell은 GitHub 알림함의 새 알림과 갱신된 thread를 macOS 시스템 알림으로 전달하는 네이티브 메뉴 막대 앱입니다. 이메일 알림을 켜지 않아도 PR, Issue, Discussion, Commit 등의 GitHub 페이지를 알림에서 바로 열 수 있습니다.

## 주요 기능

- GitHub가 안내하는 `X-Poll-Interval`에 맞춘 조건부 폴링
- thread ID와 `updated_at`을 이용한 신규·갱신 감지 및 재시작 후 중복 방지
- 시스템 알림과 메뉴의 최근 알림에서 실제 GitHub 웹 페이지 열기
- 미확인 개수, 계정 및 폴링 상태 표시
- GitHub 알림함 열기, 폴링 일시정지·재개, 설정, 종료 메뉴
- 최근 알림 10개 표시(설정에서 5, 10, 20, 50개 선택)
- 알림을 연 뒤 GitHub에서 읽음 처리(기본값: 켜짐)
- macOS 로그인 시 자동 실행

첫 동기화에서는 현재 알림함을 기준선으로만 저장합니다. 앱을 처음 실행했을 때 기존 알림이 한꺼번에 시스템 알림으로 나타나지 않으며, 이후 새로 생기거나 갱신된 thread부터 알립니다.

## 요구 사항

- macOS 14 이상
- Xcode 16 이상
- [GitHub CLI](https://cli.github.com/) `gh`
- GitHub 알림을 조회할 수 있는 활성 `gh` 로그인

RepoBell은 활성 `gh` 로그인을 재사용하며 토큰을 별도로 읽거나 저장하지 않습니다. GitHub Notifications API에는 classic PAT의 `notifications` 또는 `repo` scope가 필요합니다. fine-grained PAT와 GitHub App token은 이 API를 지원하지 않습니다.

## 시작하기

GitHub CLI에 로그인하고 알림 scope를 확인합니다.

```bash
gh auth login -h github.com
gh auth refresh -h github.com -s notifications
gh auth status -h github.com
```

여러 계정이 등록되어 있다면 RepoBell에서 사용할 계정을 활성화합니다.

```bash
gh auth switch -h github.com -u <username>
```

저장소 루트에서 앱을 빌드하고 실행합니다.

```bash
./script/build_and_run.sh
```

첫 실행에서 macOS 알림 권한을 허용하세요. RepoBell은 Dock에 표시되지 않으며 메뉴 막대의 종 아이콘에서 사용할 수 있습니다.

## 설정과 동작

- **Recent notifications**: 메뉴에 표시할 최근 알림 수를 선택합니다. 기본값은 10개입니다.
- **Mark GitHub thread as read after opening**: 메뉴 또는 시스템 알림에서 GitHub 페이지가 정상적으로 열린 뒤 해당 thread를 읽음 처리합니다. 기본값은 켜짐입니다.
- **Launch RepoBell at login**: `SMAppService.mainApp`으로 로그인 항목을 등록합니다. 승인이 필요하면 설정 화면에서 macOS 로그인 항목 설정을 바로 열 수 있습니다.
- **Pause Polling**: 현재 실행 중인 앱의 폴링을 멈춥니다. 앱을 다시 실행하면 폴링이 재개됩니다.

폴링 간격은 고정하지 않고 GitHub 응답의 `X-Poll-Interval`을 따릅니다. 변경이 없을 때는 저장한 `Last-Modified` 값을 `If-Modified-Since`로 보내고 `304 Not Modified`를 처리합니다. rate limit 응답은 `Retry-After` 또는 rate limit reset 시각을 우선 사용하며, 네트워크·서버 오류에는 최대 15분의 지수 backoff를 적용합니다.

알림 상태는 다음 파일에 원자적으로 저장됩니다.

```text
~/Library/Application Support/RepoBell/notification-state.json
```

파일에는 중복 판별과 최근 목록에 필요한 알림 메타데이터만 들어가며 GitHub token은 저장하지 않습니다.

## 개발

빌드:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild build \
  -project RepoBell.xcodeproj \
  -scheme RepoBell \
  -destination 'platform=macOS'
```

테스트:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild test \
  -project RepoBell.xcodeproj \
  -scheme RepoBell \
  -destination 'platform=macOS'
```

코드는 책임에 따라 다음과 같이 나뉩니다.

- `App`: SwiftUI scene과 AppKit delegate 연결
- `Views`: 메뉴 막대 및 설정 UI
- `Models`: GitHub 알림, 계정, 폴링 및 영속 상태
- `Stores`: 앱 상태, 중복 판별 ledger, JSON 상태 저장
- `Services`: `gh` 실행, GitHub API, URL 해석, 시스템 알림, 로그인 항목
- `Support`: 사용자 설정 키와 GitHub URL 검증

## 문제 해결

- **gh CLI not found**: `gh`가 `/opt/homebrew/bin`, `/usr/local/bin` 또는 앱의 `PATH`에 있는지 확인합니다.
- **Sign in with gh**: `gh auth status -h github.com`을 확인하고 다시 로그인합니다.
- **Notification access required**: 활성 로그인에 `notifications` 또는 `repo` scope가 있는지 확인합니다.
- **시스템 알림이 보이지 않음**: macOS 시스템 설정의 알림에서 RepoBell 권한을 확인합니다.
- **로그인 항목이 Approval required로 표시됨**: RepoBell 설정의 **Open Login Items Settings**를 눌러 macOS에서 허용합니다.

로그인 항목은 개발 빌드가 아니라 `/Applications`에 설치한 공증 배포 앱에서 최종 검증해야 합니다.

## 직접 배포

Release 구성은 Team `B8PKV4NW7H`의 Developer ID Application 인증서와 Hardened Runtime을 사용합니다. 릴리스 전에 `RepoBellNotary`라는 이름으로 `notarytool` 자격 증명을 로그인 Keychain에 저장해야 합니다.

서명된 Universal Archive와 공증 제출용 ZIP만 검증하려면 dry run을 실행합니다. 이 모드에서는 Apple 공증 서비스에 업로드하지 않습니다.

```bash
./script/release.sh --dry-run
```

공증, ticket staple, Gatekeeper 검증과 최종 ZIP 생성을 실행합니다. 실제 릴리스는 변경 사항이 없는 작업 트리에서만 진행됩니다.

```bash
./script/release.sh
```

성공하면 `dist/RepoBell-<version>.zip`과 Homebrew Cask에서 사용할 SHA-256 파일이 생성됩니다. 배포 ZIP은 공증 ticket을 앱에 staple한 뒤 새로 생성됩니다.
