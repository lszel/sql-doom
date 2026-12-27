#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# SQL DOOM port, 2026-12-27. See NOTICE.md for changes and original credits.
set -euo pipefail
cd "$(dirname "$0")"
client=docker
if [[ -n ${WSL_DISTRO_NAME:-} ]] && command -v docker.exe >/dev/null; then client=docker.exe; fi
sid=$(cat /proc/sys/kernel/random/uuid)
db=("$client" compose exec -T postgres stdbuf -o0 psql -XqAt -v ON_ERROR_STOP=1 -U doom -d doom)
if [[ ! -f app/.env ]]; then
  (umask 077; printf "POSTGRES_PASSWORD=%s\n" "$(cat /proc/sys/kernel/random/uuid)" > app/.env)
fi
printf '\033[1;33m  DOOM     Starting PostgreSQL...\033[0m\n'
"$client" compose up -d --wait postgres
saved=$(stty -g)
read -r term_h term_w < <(stty size </dev/tty)
"${db[@]}" -v loading=1 -v cols="$term_w" -v rows="$term_h" -f /sql/bootstrap.sql
if ((term_w>=239 && term_h>=74)); then
  db+=(-v ultra=1)
elif ((term_w>=159 && term_h>=50)); then
  db+=(-v large=1)
elif ((term_w>=103 && term_h>=30)); then
  db+=(-v wide=1)
elif ((term_h<26)); then
  db+=(-v short=1)
fi
exec 3> >("${db[@]}" >/dev/null)
send_key() { printf "SELECT game.command('%s','%s');\n" "$sid" "$1" >&3; }
cleanup() {
  stty "$saved"
  printf '\033[0m\033[?25h\033[?1049l'
  if [[ -z ${finished:-} ]]; then send_key q || :; fi
  exec 3>&-
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
stty -echo -icanon
printf '\033[?1049h\033[2J\033[?25l'
exec 4< <("${db[@]}" -v term_w="$term_w" -v term_h="$term_h" -v sid="$sid" < app/sql/terminal.sql 3>&-)
IFS= read -r frame <&4
"${db[@]}" -v sid="$sid" -f /sql/clock.sql </dev/null >/dev/null 3>&- 4<&- &
{ printf '%s\n' "$frame"; cat <&4; } | LC_ALL=C awk -f app/draw.awk &
viewer=$!
resize_terminal() {
  local h w
  read -r h w < <(stty size </dev/tty) || return 0
  if [[ $h =~ ^[1-9][0-9]*$ && $w =~ ^[1-9][0-9]*$ ]]; then
    printf "UPDATE game.terminal_size SET cols=%d,rows_=%d WHERE sid='%s';\n" "$w" "$h" "$sid" >&3
  fi
}
trap resize_terminal WINCH
resize_terminal
while kill -0 "$viewer" 2>/dev/null; do
  IFS= read -rsn1 -t 0.25 key || continue
  case "$key" in W|S|Z|X) send_key "$key"; continue ;; esac
  case "${key,,}" in
    ' ') send_key f ;;
    [a-z0-9]) send_key "${key,,}" ;;
  esac
done
wait "$viewer" || :
finished=1
