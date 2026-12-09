#!/bin/bash
# Session hooks for persistent production storage (the private
# OpenMontage-Production repository checked out beside this one).
#
#   production-storage.sh session-start   link projects/, rebuild large files, list open paid jobs
#   production-storage.sh stop            save and push; a failure is never hidden
#
# Nothing here is silenced. Every problem is printed and handed to the agent,
# which must tell the user.
OM="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
TAG="[production-storage]"
ATTACH="Attach the private repository OpenMontage-Production to this session, clone it beside $OM, then run its scripts/session-start.sh \"$OM\"."

find_store() {
  local d
  for d in "$OM"/../*/; do
    if [ -f "$d/model_preferences.yaml" ] && [ -f "$d/scripts/save.sh" ]; then (cd "$d" && pwd); return 0; fi
  done
  return 1
}
has_unlinked_projects() {
  [ -d "$OM/projects" ] && [ ! -L "$OM/projects" ] && \
    find "$OM/projects" -mindepth 2 -maxdepth 2 -name project.json 2>/dev/null | grep -q .
}

case "${1:-}" in
  session-start)
    if STORE="$(find_store)"; then
      out="$(bash "$STORE/scripts/session-start.sh" "$OM" 2>&1)"; rc=$?
      echo "$TAG $out"
      if [ $rc -ne 0 ]; then
        echo "$TAG ERROR: storage could not be linked or restored (exit $rc). Project work is NOT persistent. Tell the user now and fix this before any production work."
      fi
      PY="$OM/.venv/bin/python"; [ -x "$PY" ] || PY="python3"
      pend="$("$PY" "$STORE/scripts/mcp_asset.py" pending 2>&1)"; prc=$?
      if [ $prc -eq 4 ]; then
        echo "$TAG OPEN PAID GENERATIONS from an earlier session. Tell the user, and resolve each one before submitting anything:"
        echo "$pend"
      elif [ $prc -ne 0 ]; then
        echo "$TAG ERROR: could not read the generation ledger (exit $prc): $pend"
      fi
    else
      echo "$TAG WARNING: the production storage repository is not present. Projects, checkpoints, prompts and generated assets will NOT survive this session. Tell the user. $ATTACH"
    fi
    exit 0
    ;;
  stop)
    input="$(cat 2>/dev/null)"
    again=0; echo "$input" | grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true' && again=1
    report() {
      # First time: block the stop so the agent reports it. If it is already
      # responding to this hook, show the message to the user without looping.
      echo "$TAG $1" >&2
      [ "$again" = 1 ] && exit 1
      exit 2
    }
    if ! STORE="$(find_store)"; then
      if has_unlinked_projects; then
        report "NOT SAVED: project work exists in $OM/projects but the production storage repository is missing. Tell the user. $ATTACH"
      fi
      exit 0
    fi
    if has_unlinked_projects; then
      report "NOT SAVED: $OM/projects is not linked to storage. Run: bash \"$STORE/scripts/session-start.sh\" \"$OM\" and tell the user."
    fi
    out="$(bash "$STORE/scripts/save.sh" "Auto-save at end of turn" 2>&1)"; rc=$?
    case $rc in
      0) exit 0 ;;
      3) report "Saved. Tell the user that large files were stored in parts: $out" ;;
      *) report "AUTO-SAVE FAILED (exit $rc). Tell the user exactly what failed and that the latest work is not yet persistent: $out" ;;
    esac
    ;;
  *)
    echo "usage: production-storage.sh session-start|stop" >&2; exit 64 ;;
esac
