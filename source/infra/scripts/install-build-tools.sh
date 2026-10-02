#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 오늘만 - Phase 3: GitLab Runner 빌드 도구 설치 (EC2 호스트)
#
# 러너는 gitlab-runner 계정으로 잡을 실행하므로 /home/ubuntu 아래에 설치하면
# 접근할 수 없다. 따라서 /opt 에 설치하고 소유권을 gitlab-runner 로 넘긴다.
# Flutter 는 자기 디렉터리에 캐시를 쓰기 때문에 읽기 권한만으론 부족하다.
#
# 사용법:  sudo bash infra/scripts/install-build-tools.sh
# 멱등:    이미 설치된 항목은 건너뛴다.
# ---------------------------------------------------------------------------
set -euo pipefail

RUNNER_USER="gitlab-runner"
FLUTTER_VERSION="3.47.2"          # FE_APP/pubspec.yaml 의 sdk: ^3.13.1 (Dart 3.13.2) 충족
FLUTTER_SHA256="447878859d01ca9bfdb99a85f245af07ed8a15fedcd9d189c4749e8e92d1f185"
CMDLINE_TOOLS="commandlinetools-linux-16111833_latest.zip"
ANDROID_API="36"                  # flutter.compileSdkVersion = 36, targetSdk = 36, minSdk = 24
BUILD_TOOLS="36.0.0"
FLUTTER_DIR="/opt/flutter"
ANDROID_DIR="/opt/android-sdk"

log() { echo "== $*"; }

[ "$(id -u)" -eq 0 ] || { echo "sudo 로 실행하세요"; exit 1; }
id "$RUNNER_USER" >/dev/null 2>&1 || { echo "$RUNNER_USER 계정이 없습니다. gitlab-runner 를 먼저 설치하세요"; exit 1; }

# ---------------------------------------------------------------------------
# 0. shell executor 필수 조치
#    Ubuntu 기본 .bash_logout 은 clear_console 을 호출하는데, tty 가 없으면
#    종료코드 1 을 반환한다. 이 값이 잡의 종료코드를 덮어써서 모든 잡이
#    "prepare environment: exit status 1" 로 실패한다.
# ---------------------------------------------------------------------------
if [ -f "/home/$RUNNER_USER/.bash_logout" ]; then
  log ".bash_logout 무력화 (shell executor 필수)"
  mv "/home/$RUNNER_USER/.bash_logout" "/home/$RUNNER_USER/.bash_logout.disabled"
fi

# ---------------------------------------------------------------------------
# 1. OS 패키지
# ---------------------------------------------------------------------------
log "OS 패키지 설치"
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  curl git unzip zip xz-utils \
  openjdk-17-jdk-headless \
  sqlite3          # DB 진단용 CLI (infra/README.md 의 조회 명령들이 이걸 쓴다)
# openjdk-17: AGP 9.1.0 / VERSION_17 요구

# ---------------------------------------------------------------------------
# 2. Flutter SDK (버전 고정 tarball — git clone 보다 재현성이 높다)
# ---------------------------------------------------------------------------
if [ -x "$FLUTTER_DIR/bin/flutter" ]; then
  log "Flutter 이미 설치됨: $($FLUTTER_DIR/bin/flutter --version 2>/dev/null | head -1)"
else
  log "Flutter $FLUTTER_VERSION 다운로드"
  url="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
  curl -fsSL -o /tmp/flutter.tar.xz "$url"
  echo "$FLUTTER_SHA256  /tmp/flutter.tar.xz" | sha256sum -c -
  tar -xf /tmp/flutter.tar.xz -C /opt
  rm -f /tmp/flutter.tar.xz
  chown -R "$RUNNER_USER:$RUNNER_USER" "$FLUTTER_DIR"
fi

# ---------------------------------------------------------------------------
# 3. Android SDK command-line tools
#    Android Studio 는 설치하지 않는다 — 서버에 GUI 는 불필요하다.
# ---------------------------------------------------------------------------
if [ -x "$ANDROID_DIR/cmdline-tools/latest/bin/sdkmanager" ]; then
  log "cmdline-tools 이미 설치됨"
else
  log "cmdline-tools 다운로드"
  mkdir -p "$ANDROID_DIR/cmdline-tools"
  curl -fsSL -o /tmp/cmdline-tools.zip "https://dl.google.com/android/repository/$CMDLINE_TOOLS"
  unzip -q /tmp/cmdline-tools.zip -d "$ANDROID_DIR/cmdline-tools"
  mv "$ANDROID_DIR/cmdline-tools/cmdline-tools" "$ANDROID_DIR/cmdline-tools/latest"
  rm -f /tmp/cmdline-tools.zip
  chown -R "$RUNNER_USER:$RUNNER_USER" "$ANDROID_DIR"
fi

# ---------------------------------------------------------------------------
# 4. 환경변수 — 모든 로그인 셸에 적용 (CI 잡은 bash -l 로 실행된다)
# ---------------------------------------------------------------------------
log "환경변수 등록: /etc/profile.d/flutter-android.sh"
cat > /etc/profile.d/flutter-android.sh <<'EOF'
# 오늘만 CI 빌드 환경 (infra/scripts/install-build-tools.sh 가 생성)
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
export ANDROID_HOME=/opt/android-sdk
export ANDROID_SDK_ROOT=/opt/android-sdk
export PATH="$PATH:/opt/flutter/bin:/opt/android-sdk/cmdline-tools/latest/bin:/opt/android-sdk/platform-tools"
EOF
chmod 644 /etc/profile.d/flutter-android.sh

# ---------------------------------------------------------------------------
# 5. SDK 패키지 + 라이선스
#    NDK 는 첫 빌드 때 AGP 가 자동으로 받는다(약 2.1GB). 미리 받지 않는다.
# ---------------------------------------------------------------------------
log "SDK 패키지 설치 (platform-tools, android-$ANDROID_API, build-tools $BUILD_TOOLS)"
sudo -u "$RUNNER_USER" bash -lc "cd /home/$RUNNER_USER && \
  sdkmanager 'platform-tools' 'platforms/android-$ANDROID_API' 'build-tools/$BUILD_TOOLS'" </dev/null

log "라이선스 동의"
sudo -u "$RUNNER_USER" bash -lc "cd /home/$RUNNER_USER && yes | flutter doctor --android-licenses" </dev/null >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# 6. Flutter 설정 및 확인
# ---------------------------------------------------------------------------
log "Flutter 설정"
sudo -u "$RUNNER_USER" bash -lc "cd /home/$RUNNER_USER && \
  flutter config --no-analytics --android-sdk $ANDROID_DIR" </dev/null >/dev/null 2>&1

log "flutter doctor"
sudo -u "$RUNNER_USER" bash -lc "cd /home/$RUNNER_USER && flutter doctor" </dev/null || true

cat <<'EOF'

== 완료 ==
Chrome / Linux desktop 항목의 X 는 무시해도 된다 (APK 빌드에 무관).
"Android license status unknown" 도 표시 문제다 — flutter doctor 가 새 android CLI
출력을 파싱하지 못해서 생기며, /opt/android-sdk/licenses/ 에 파일은 생성돼 있다.
실제 판정 기준은 flutter build apk 성공 여부다.
EOF
