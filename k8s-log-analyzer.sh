#!/usr/bin/env bash
# k8s-log-analyzer.sh
# Fetch pod logs (oc/kubectl) and perform basic error analysis

set -u

PROGNAME=$(basename "$0")

usage(){
  cat <<EOF
Usage: $PROGNAME -n NAMESPACE -p POD_NAME_OR_PARTIAL [-c CONTAINER] [-l LINES] [-g GREP] [-o OUTFILE] [--auto]

Options:
  -n NAMESPACE        Kubernetes/OpenShift namespace (required)
  -p POD              Pod name or partial pod name to match (required)
  -c CONTAINER        Container name (optional)
  -l LINES            Number of log lines to inspect (default: 500)
  -g GREP             Additional grep filter to apply to logs (optional)
  -o OUTFILE          Save fetched logs to this file (optional)
  --auto              Auto-select first matching running pod if multiple matches
  -h|--help           Show this help

Examples:
  $PROGNAME -n myns -p myapp -c mycontainer -l 1000 -o logs.txt
  $PROGNAME -n myns -p myapp --auto -g "timeout|refused"
EOF
}

die(){ echo "ERROR: $*" >&2; exit 2; }

color(){
  local code=$1; shift
  if [ -t 1 ]; then printf "\e[%sm%s\e[0m" "$code" "$*"; else printf "%s" "$*"; fi
}

GREEN="32"; YELLOW="33"; RED="31"; BLUE="34"

# Default values
LINES=500
CONTAINER=""
GREP_FILTER=""
OUTFILE=""
AUTO_SELECT=0

# Parse args
ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n) NAMESPACE="$2"; shift 2;;
    -p) POD_PARTIAL="$2"; shift 2;;
    -c) CONTAINER="$2"; shift 2;;
    -l) LINES="$2"; shift 2;;
    -g) GREP_FILTER="$2"; shift 2;;
    -o) OUTFILE="$2"; shift 2;;
    --auto) AUTO_SELECT=1; shift;;
    -h|--help) usage; exit 0;;
    *) ARGS+=("$1"); shift;;
  esac
done

# Validate required
if [ -z "${NAMESPACE:-}" ] || [ -z "${POD_PARTIAL:-}" ]; then
  usage; die "namespace and pod are required"
fi

# Choose oc or kubectl
KCMD=""
if command -v oc >/dev/null 2>&1; then KCMD=oc; fi
if [ -z "$KCMD" ] && command -v kubectl >/dev/null 2>&1; then KCMD=kubectl; fi
[ -z "$KCMD" ] && die "neither 'oc' nor 'kubectl' found in PATH"

echo "Using command: $(color $BLUE $KCMD)"

resolve_pod(){
  local ns="$1" part="$2"
  mapfile -t matches < <($KCMD get pods -n "$ns" -o jsonpath='{range .items[*]}{.metadata.name}|{.status.phase}\n{end}' 2>/dev/null | grep -i "$part" || true)
  if [ ${#matches[@]} -eq 0 ]; then
    die "no pods matching '$part' found in namespace '$ns'"
  fi
  running=()
  for m in "${matches[@]}"; do
    name=${m%%|*}
    phase=${m##*|}
    if [ "${phase,,}" = "running" ]; then running+=("$name"); fi
  done
  if [ ${#running[@]} -eq 1 ]; then
    echo "${running[0]}"; return 0
  elif [ ${#running[@]} -gt 1 ]; then
    echo "Multiple running pods matched:" >&2
    for i in "${running[@]}"; do echo "  - $i" >&2; done
    if [ "$AUTO_SELECT" -eq 1 ]; then
      echo "Selecting first match: ${running[0]}" >&2
      echo "${running[0]}"
      return 0
    else
      die "ambiguous pod name; use a more specific name or --auto to pick first"
    fi
  fi
  echo "No running pods matched; using first match: ${matches[0]%%|*}" >&2
  echo "${matches[0]%%|*}"
}

POD_FULL=$(resolve_pod "$NAMESPACE" "$POD_PARTIAL") || exit 2

echo "Namespace: $(color $GREEN $NAMESPACE)"; echo "Pod: $(color $GREEN $POD_FULL)"
[ -n "$CONTAINER" ] && echo "Container: $(color $GREEN $CONTAINER)"
echo "Inspecting last $LINES lines"

# Prepare log command
LOG_CMD=("$KCMD" logs "$POD_FULL" -n "$NAMESPACE" --tail="$LINES")
[ -n "$CONTAINER" ] && LOG_CMD+=( -c "$CONTAINER" )

# Fetch logs
TMP_LOG=$(mktemp /tmp/k8slogs.XXXXXX)
echo "Fetching logs..."
"${LOG_CMD[@]}" > "$TMP_LOG" 2>&1 || true
if [ -s "$TMP_LOG" ]; then
  echo "Logs saved to $TMP_LOG"
  if [ -n "$OUTFILE" ]; then
    cp "$TMP_LOG" "$OUTFILE" && echo "Also saved logs to $OUTFILE"
  fi
else
  die "no logs returned (empty output)"
fi

# Optionally apply extra grep filter
if [ -n "$GREP_FILTER" ]; then
  FILTERED_LOG=$(mktemp /tmp/k8slogs.filtered.XXXXXX)
  echo "Applying grep filter: $GREP_FILTER"
  grep -i -E "$GREP_FILTER" "$TMP_LOG" > "$FILTERED_LOG" || true
  mv "$FILTERED_LOG" "$TMP_LOG"
fi

# Error analysis
PATTERNS='ERROR|Exception|Failed|Crash|Timeout|Connection refused'
echo "Scanning logs for error patterns..."

MATCHES_FILE=$(mktemp /tmp/k8slogs.matches.XXXXXX)
grep -i -n -E -B3 -A3 "$PATTERNS" "$TMP_LOG" > "$MATCHES_FILE" || true

if [ ! -s "$MATCHES_FILE" ]; then
  echo "No error patterns detected in the inspected logs."
  echo "Pod: $POD_FULL"; echo "Namespace: $NAMESPACE";
  exit 0
fi

echo
echo "--- Error Summary ---"
echo "Pod: $POD_FULL"
echo "Namespace: $NAMESPACE"

echo
echo "Detected error occurrences (contexts):"
awk -v RS="" -v ORS="\n---\n" '{print $0}' "$MATCHES_FILE" | nl -ba -v1 -w2 -s'. ' | sed -n '1,200p'

echo
echo "Pattern counts:"
for p in ERROR Exception Failed Crash Timeout "Connection refused"; do
  cnt=$(grep -i -E "$p" "$TMP_LOG" | wc -l)
  if [ "$cnt" -gt 0 ]; then
    printf "  %-20s : %s\n" "$p" "$cnt"
  fi
done

echo
echo "Suggested possible causes:"
echo "  - 'Connection refused' -> downstream service unreachable, wrong host/port, service not running, network policy/blocking"
echo "  - 'Timeout' -> network latency, overloaded service, resource starvation, slow DB queries"
echo "  - 'Crash' or repeated 'Failed' -> application exception, OOM killer, native crash, misconfiguration"
echo "  - 'Exception' or 'ERROR' -> application-level error, stack traces; inspect surrounding lines for root cause"

echo
echo "Full matching contexts saved in: $MATCHES_FILE"
echo "Full fetched logs saved in: $TMP_LOG"

echo
echo "To re-run with same parameters, run:"
echo "  ${PROGNAME} -n $NAMESPACE -p $POD_PARTIAL ${CONTAINER:+-c $CONTAINER} -l $LINES ${GREP_FILTER:+-g '$GREP_FILTER'} ${OUTFILE:+-o $OUTFILE}"

exit 0
