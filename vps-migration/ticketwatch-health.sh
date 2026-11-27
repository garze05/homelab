#!/usr/bin/env bash
# Sourced by phase1.sh; status is read-only and never starts/stops the monitor.
ticketwatch_status_is_healthy() {
  local output="$1" service
  [[ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" == 4 ]] || return 1
  for service in monitor vnc chrome xvfb; do
    printf '%s\n' "$output" |
      grep -Fxq "ticketwatch-$service@cuenta_damaris.service: active" || return 1
  done
}

check_ticketwatch() {
  local output uid
  uid="$(id -u garze05)" || return 1
  if ! output="$(runuser -u garze05 -- env \
    XDG_RUNTIME_DIR="/run/user/$uid" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
    /home/garze05/ticketwatch/bin/ticketwatchctl status cuenta_damaris)"; then
    echo "ALERTA: no se pudo consultar ticketwatch / cuenta_damaris." >&2
    return 1
  fi
  printf '%s\n' "$output"
  if ! ticketwatch_status_is_healthy "$output"; then
    echo "ALERTA: cuenta_damaris tiene servicios no activos o una respuesta incompleta." >&2
    return 1
  fi
}

ticketwatch_exit_check() {
  local code="$1"
  echo "=== Final ticketwatch / cuenta_damaris check ==="
  if ! check_ticketwatch; then
    echo "ALERTA: revisión de ticketwatch fallida; no reiniciar servicios automáticamente." >&2
    if [[ "$code" == 0 ]]; then code=1; fi
  fi
  exit "$code"
}
