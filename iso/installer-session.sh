# Keep the installer on one screen. Cage otherwise stretches the wizard
# across every connected output, so a second display hides part of the window.
# Returning from another virtual terminal enables those outputs again, so the
# same layout has to be restored for as long as the installer is running.

output_names() {
  wlr-randr 2>/dev/null | awk 'NF && $0 !~ /^[[:space:]]/ { print $1 }'
}

choose_output() {
  local name
  for name in "$@"; do
    case "$name" in
      eDP*)
        printf '%s\n' "$name"
        return 0
        ;;
    esac
  done
  printf '%s\n' "$1"
}

output_field() {
  local wanted="$1" field="$2"
  wlr-randr 2>/dev/null | awk -v wanted="$wanted" -v field="$field" '
    NF && $0 !~ /^[[:space:]]/ { current = $1; next }
    current == wanted && $1 == field ":" { print $2; exit }
  '
}

layout_needs_fix() {
  local keep="$1"
  shift
  local name enabled position

  [ "$(output_field "$keep" Enabled)" = "yes" ] || return 0
  position="$(output_field "$keep" Position)"
  [ "$position" = "0,0" ] || return 0

  for name in "$@"; do
    [ "$name" = "$keep" ] && continue
    enabled="$(output_field "$name" Enabled)"
    [ "$enabled" = "no" ] || return 0
  done
  return 1
}

configure_outputs() {
  local keep name
  local -a names=()

  mapfile -t names < <(output_names)
  [ "${#names[@]}" -gt 1 ] || return 0

  keep="$(choose_output "${names[@]}")"
  layout_needs_fix "$keep" "${names[@]}" || return 0

  wlr-randr --output "$keep" --on || true
  for name in "${names[@]}"; do
    if [ "$name" != "$keep" ]; then
      wlr-randr --output "$name" --off || true
    fi
  done

  # A disabled neighbour can leave the kept output away from the origin.
  # Cage then draws the fullscreen window across the old bounding box, and
  # the visible screen shows only part of it.
  wlr-randr --output "$keep" --pos 0,0 || true

  # Give cage a moment to resize the layout before the wizard goes fullscreen.
  sleep 0.3
}

for _ in 1 2 3 4 5 6 7 8 9 10; do
  if wlr-randr >/dev/null 2>&1; then
    configure_outputs
    break
  fi
  sleep 0.2
done

(
  while true; do
    sleep 1
    configure_outputs
  done
) &

exec installer-wizard
