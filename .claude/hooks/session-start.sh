#!/bin/bash
# Installs what Public Purse needs in a Claude Code cloud session:
# a pinned Flutter SDK (with web artifacts), the app's Dart packages,
# and the backend's Python packages. Each step is skipped when already done.
set -euo pipefail

if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
  exit 0
fi

cd "${CLAUDE_PROJECT_DIR:-.}"

FLUTTER_VERSION="3.50.1"
FLUTTER_ROOT_DIR="/opt/flutter-sdk"
FLUTTER_HOME="$FLUTTER_ROOT_DIR/flutter"
FLUTTER="$FLUTTER_HOME/bin/flutter"
marker="$FLUTTER_HOME/.session-start-version"

# Runs a command silently; prints its output only if it fails.
quiet() {
  local out
  if ! out="$("$@" 2>&1)"; then
    echo "$out" >&2
    return 1
  fi
}

# 1. Flutter SDK, pinned. Reinstall only when missing or a different version.
if [ "$(cat "$marker" 2>/dev/null)" != "$FLUTTER_VERSION" ]; then
  echo "Installing Flutter $FLUTTER_VERSION..." >&2
  rm -rf "$FLUTTER_HOME"
  mkdir -p "$FLUTTER_ROOT_DIR"
  curl -sSfL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
    | tar -xJ -C "$FLUTTER_ROOT_DIR"
  git config --global --add safe.directory "$FLUTTER_HOME"
  quiet "$FLUTTER" --disable-analytics
  quiet "$FLUTTER" config --no-cli-animations
  quiet "$FLUTTER" precache --web
  echo "$FLUTTER_VERSION" > "$marker"
fi

# 2. Dart packages for the app. The hash file lives in app/.dart_tool (git-ignored).
apphashes=app/.dart_tool/.session-start.sha256
if ! sha256sum --check --status "$apphashes" 2>/dev/null; then
  rm -f "$apphashes"
  (cd app && quiet "$FLUTTER" pub get)
  sha256sum .claude/hooks/session-start.sh app/pubspec.yaml app/pubspec.lock > "$apphashes" || rm -f "$apphashes"
fi

# 3. Python packages for the backend, into the system Python.
pyhashes="$(python3 -I -c 'import sysconfig; print(sysconfig.get_path("purelib"))')/.session-start.sha256"
if ! sha256sum --check --status "$pyhashes" 2>/dev/null; then
  rm -f "$pyhashes"
  python3 -m pip install -q --disable-pip-version-check --root-user-action=ignore -r backend/requirements.txt
  sha256sum "$PWD/.claude/hooks/session-start.sh" "$PWD/backend/requirements.txt" > "$pyhashes" || rm -f "$pyhashes"
fi

# 4. Every session: put flutter and dart on PATH, keep tool output short.
if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
  {
    echo "export PATH=\"$FLUTTER_HOME/bin:\$PATH\""
    echo "export FLUTTER_SUPPRESS_ANALYTICS=true"
    echo "export PUB_SUMMARY_ONLY=true"
  } >> "$CLAUDE_ENV_FILE"
fi
