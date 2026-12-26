#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEV_APP_NAME="${OMNIWM_DEV_APP_NAME:-OmniSpaceWM}"
DEV_BUNDLE_ID="works.summitcode.omnispacewm"
DEV_IDENTITY="${OMNIWM_SIGNING_IDENTITY:-OmniSpaceWM}"
INSTALL_DIR="${OMNIWM_DEV_INSTALL_DIR:-$HOME/Applications}"
RELEASE_APP="${OMNIWM_RELEASE_APP:-/Applications/OmniWM.app}"
RELEASE_BUNDLE_ID="com.barut.OmniWM"
DEV_APP="$INSTALL_DIR/$DEV_APP_NAME.app"

fail() {
  echo "omniwm-dev: $*" >&2
  exit 1
}

usage() {
  echo "Usage: $0 install | use dev | use release" >&2
  exit 64
}

validate_destination() {
  case "$DEV_APP_NAME" in
    ''|.|..|*/*) fail "the app name must be a single directory name" ;;
  esac
  case "$INSTALL_DIR" in
    /*) ;;
    *) fail "OMNIWM_DEV_INSTALL_DIR must be an absolute path" ;;
  esac
  python3 - "$DEV_APP" "$RELEASE_APP" "$ROOT_DIR/dist" <<'PYTHON'
import os
import sys

def folders(path):
    # One folder can have several real paths, such as /Users and /System/Volumes/Data/Users.
    while True:
        if os.path.exists(path):
            yield os.stat(path)
        if path == os.path.dirname(path):
            return
        path = os.path.dirname(path)


def contains(outer, inner):
    if os.path.commonpath([outer, inner]) == outer:
        return True
    return os.path.exists(outer) and any(os.path.samestat(os.stat(outer), folder) for folder in folders(inner))


def overlap(one, other):
    return contains(one, other) or contains(other, one)


dev, release, packaged = map(os.path.realpath, sys.argv[1:])
if overlap(dev, release):
    sys.exit("omniwm-dev: the OmniSpaceWM and OmniWM installation paths must not overlap")
if overlap(dev, packaged):
    sys.exit("omniwm-dev: OmniSpaceWM cannot be installed in the folder dist, where it is built")
PYTHON
}

quit_other_copies() {
  osascript -l JavaScript - "${1:-}" "$RELEASE_BUNDLE_ID" "$RELEASE_BUNDLE_ID.dev" "$DEV_BUNDLE_ID" <<'JAVASCRIPT'
ObjC.import("AppKit");
function run(args) {
    const keepPath = ObjC.unwrap($(args[0]).stringByStandardizingPath.stringByResolvingSymlinksInPath);
    const own = args[args.length - 1];
    let keptPID = 0;
    for (const identifier of args.slice(1)) {
        const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(identifier);
        for (let index = 0; index < apps.count; index++) {
            const app = apps.objectAtIndex(index);
            const appPath = ObjC.unwrap(app.bundleURL.path.stringByResolvingSymlinksInPath);
            if (args[0] && appPath === keepPath) {
                keptPID = app.processIdentifier;
            } else if (identifier !== own) {
                throw new Error("OmniWM (" + identifier + ") is running; quit it yourself and try again.");
            } else if (!app.terminate) {
                throw new Error("Could not quit " + identifier + "; quit it manually and try again.");
            }
        }
    }
    return keptPID;
}
JAVASCRIPT
}

exists() {
  [ -e "$1" ] || [ -L "$1" ]
}

require_own_app() {
  local app="${1:-$DEV_APP}" identifier
  exists "$app" || return 0
  identifier="$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null)" || identifier=""
  [ "$identifier" = "$DEV_BUNDLE_ID" ] || fail "$DEV_APP is not OmniSpaceWM; move it away or choose another name"
}

# Unlike mv, this fails if something is in the new place, and never replaces it or moves into it.
rename() {
  python3 -c '
import ctypes, os, sys
RENAME_EXCL = 4
if ctypes.CDLL(None, use_errno=True).renamex_np(*map(os.fsencode, sys.argv[1:]), RENAME_EXCL):
    sys.exit("omniwm-dev: could not move to " + sys.argv[2] + ": " + os.strerror(ctypes.get_errno()))
' "$1" "$2"
}

undo_replacement() {
  local status=$?
  rm -rf "$STAGED_APP"
  if exists "$PREVIOUS_APP" && ! rename "$PREVIOUS_APP" "$DEV_APP"; then
    echo "omniwm-dev: the app that was installed before is now $PREVIOUS_APP" >&2
  fi
  exit "$status"
}

replace_app() {
  STAGED_APP="$INSTALL_DIR/.$DEV_APP_NAME.new-$$"
  PREVIOUS_APP="$INSTALL_DIR/.$DEV_APP_NAME.previous-$$"
  mkdir -p "$INSTALL_DIR"
  if exists "$STAGED_APP" || exists "$PREVIOUS_APP"; then
    fail "$STAGED_APP or $PREVIOUS_APP is in the way; move it away and try again"
  fi
  trap undo_replacement EXIT
  mv "$ROOT_DIR/dist/$DEV_APP_NAME.app" "$STAGED_APP"
  if exists "$DEV_APP"; then
    rename "$DEV_APP" "$PREVIOUS_APP"
    require_own_app "$PREVIOUS_APP"
  fi
  rename "$STAGED_APP" "$DEV_APP"
  trap - EXIT
  rm -rf "$PREVIOUS_APP"
}

wait_for_no_other_omniwm() {
  local keep_pid="${1:-0}" pids status attempt
  for ((attempt = 0; attempt < 40; attempt++)); do
    if pids="$(pgrep -x "OmniWM|OmniSpaceWM")"; then
      [ "$pids" = "$keep_pid" ] && return 0
    else
      status=$?
      [ "$status" -eq 1 ] && return 0
      fail "could not inspect running OmniWM and OmniSpaceWM processes"
    fi
    sleep 0.25
  done
  fail "an OmniWM or OmniSpaceWM process is still running; quit it manually and try again"
}

open_copy() {
  local command=(open) key value
  for key in XDG_CONFIG_HOME XDG_STATE_HOME OMNIWM_SOCKET; do
    if value="$(printenv "$key")"; then
      command+=(--env "$key=$value")
    fi
  done
  "${command[@]}" "$1"
}

install_dev() {
  validate_destination
  require_own_app
  OMNIWM_APP_NAME="$DEV_APP_NAME" \
  OMNIWM_BUNDLE_ID="$DEV_BUNDLE_ID" \
  OMNIWM_SIGNING_IDENTITY="$DEV_IDENTITY" \
    "$ROOT_DIR/Scripts/package-app.sh" debug dev

  require_own_app
  quit_other_copies >/dev/null
  wait_for_no_other_omniwm
  replace_app
  echo "omniwm-dev: installed $DEV_APP"
  open_copy "$DEV_APP" || fail "$DEV_APP is installed, but could not be opened; open it yourself"
}

use_copy() {
  local app keep_pid
  case "${1:-}" in
    dev) app="$DEV_APP" ;;
    release) app="$RELEASE_APP" ;;
    *) usage ;;
  esac
  [ -d "$app" ] || fail "$app is missing; run 'make dev-install' to build OmniSpaceWM"
  if [ "$1" = dev ]; then require_own_app; fi
  keep_pid="$(quit_other_copies "$app")"
  wait_for_no_other_omniwm "$keep_pid"
  open_copy "$app"
}

case "${1:-}" in
  install) install_dev ;;
  use) use_copy "${2:-}" ;;
  *) usage ;;
esac
