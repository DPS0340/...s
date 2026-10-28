#!/usr/bin/env bash
# Claude Desktop launcher for KDE Plasma Wayland with kime.
#
# CachyOS's claude-desktop package installs /usr/bin/claude-desktop as a bare
# symlink to Electron, so ~/.config/claude-desktop-flags.conf is not read and
# Claude starts on native Wayland. kime's Wayland frontend does not work on this
# setup, which leaves Claude and Claude Code without Korean input. Run Claude on
# XWayland with GTK3 and route GTK input through XIM, which kime-xim serves; the
# host GTK3 has no im-kime.so module.
#
# Home Manager installs this as ~/.local/bin/claude-desktop. That directory
# precedes /usr/bin in the Plasma PATH, and the desktop entries Claude generates
# call "claude-desktop" by name.
set -euo pipefail

electron=/usr/lib/claude-desktop/claude-desktop
if [[ ! -x $electron ]]; then
  echo "claude-desktop: $electron not found; install the claude-desktop package" >&2
  exit 127
fi

flags=()
conf="${XDG_CONFIG_HOME:-${HOME:-}/.config}/claude-desktop-flags.conf"
if [[ -r $conf ]]; then
  while IFS= read -r line || [[ -n $line ]]; do
    line="${line%%#*}"
    [[ -n ${line//[[:space:]]/} ]] || continue
    read -r -a words <<<"$line"
    flags+=("${words[@]}")
  done <"$conf"
fi

defaults=()
if [[ ${XMODIFIERS:-} == *@im=kime* ]]; then
  has_platform=0
  has_gtk=0
  for f in "${flags[@]}" "$@"; do
    case $f in
      --ozone-platform=* | --ozone-platform-hint=*) has_platform=1 ;;
      --gtk-version=*) has_gtk=1 ;;
    esac
  done
  ((has_platform)) || defaults+=(--ozone-platform=x11)
  ((has_gtk)) || defaults+=(--gtk-version=3)
  export GTK_IM_MODULE="${CLAUDE_DESKTOP_GTK_IM_MODULE:-xim}"
fi

exec "$electron" "${defaults[@]}" "${flags[@]}" "$@"
