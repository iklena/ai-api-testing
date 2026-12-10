#!/usr/bin/env bash
# Jira gate for the weekly Newman regression.
#
# 1. Fails (non-zero exit) if the Jira credentials are missing.
# 2. Verifies the login with GET /rest/api/3/myself and fails unless Jira
#    returns a real, active user. Jira can answer an anonymous request with
#    HTTP 200 and an empty search result, which would silently look like
#    "no tickets", so an unauthenticated session must never get this far.
# 3. Searches GET /rest/api/3/search/jql for tickets of the project
#    JIRA_PROJECT with the label JIRA_LABEL in the status JIRA_STATUS and lists
#    them (with links) in the run summary.
# 4. Writes run_regression=true|false to $GITHUB_OUTPUT: true only if at
#    least one ticket was found.
#
# Required env: JIRA_BASE_URL, JIRA_EMAIL, JIRA_API_TOKEN
# Optional env: JIRA_PROJECT (PET), JIRA_LABEL (api-testing), JIRA_STATUS (Fixed)
set -euo pipefail

JIRA_BASE_URL="${JIRA_BASE_URL%/}"
JIRA_PROJECT="${JIRA_PROJECT:-PET}"
JIRA_LABEL="${JIRA_LABEL:-api-testing}"
JIRA_STATUS="${JIRA_STATUS:-Fixed}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
OUTPUT="${GITHUB_OUTPUT:-/dev/null}"

fail() {
  # The message must never contain secrets.
  echo "::error title=Jira gate failed::$1"
  {
    echo "## Jira gate: FAILED"
    echo
    echo "$1"
  } >> "$SUMMARY"
  {
    echo "run_regression=false"
    echo "ticket_count=0"
  } >> "$OUTPUT"
  exit 1
}

if [ -z "${JIRA_BASE_URL:-}" ]; then
  fail "JIRA_BASE_URL is not set."
fi

# --- 1. Secrets must be present -------------------------------------------
missing=""
[ -n "${JIRA_EMAIL:-}" ] || missing="${missing} JIRA_EMAIL"
[ -n "${JIRA_API_TOKEN:-}" ] || missing="${missing} JIRA_API_TOKEN"
if [ -n "$missing" ]; then
  fail "Missing repository secret(s):${missing}. Add them under Settings -> Secrets and variables -> Actions. The regression is not run without a verified Jira login."
fi

work="$(mktemp -d)"

# jira_get OUTPUT_FILE URL [curl args...] -> prints the HTTP status code.
jira_get() {
  local out="$1" url="$2"
  shift 2
  curl --silent --show-error --max-time 30 \
    --user "${JIRA_EMAIL}:${JIRA_API_TOKEN}" \
    --header "Accept: application/json" \
    --output "$out" --write-out '%{http_code}' \
    "$@" "$url"
}

# --- 2. Verify that this is a real login ----------------------------------
code="$(jira_get "$work/myself.json" "$JIRA_BASE_URL/rest/api/3/myself")" ||
  fail "Could not reach Jira at ${JIRA_BASE_URL} (network error) while checking the login."

if [ "$code" != "200" ]; then
  fail "Jira login check failed: GET /rest/api/3/myself returned HTTP ${code} (expected 200). Check the JIRA_EMAIL and JIRA_API_TOKEN secrets: the token must belong to JIRA_EMAIL and must not be expired or revoked."
fi

account_id="$(jq -r '.accountId // empty' "$work/myself.json" 2>/dev/null || true)"
active="$(jq -r '.active // false' "$work/myself.json" 2>/dev/null || true)"
display_name="$(jq -r '.displayName // "unknown"' "$work/myself.json" 2>/dev/null || true)"

if [ -z "$account_id" ] || [ "$active" != "true" ]; then
  fail "Jira answered GET /rest/api/3/myself with HTTP 200 but not with an authenticated, active user (anonymous access?). Refusing to continue: an anonymous search would silently return 0 tickets."
fi
echo "Authenticated in Jira as: ${display_name}"

# --- 3. Search ------------------------------------------------------------
jql="project = \"${JIRA_PROJECT}\" AND labels = \"${JIRA_LABEL}\" AND status = \"${JIRA_STATUS}\" ORDER BY key ASC"

code="$(jira_get "$work/search.json" "$JIRA_BASE_URL/rest/api/3/search/jql" \
  --get \
  --data-urlencode "jql=${jql}" \
  --data-urlencode "fields=summary,status" \
  --data-urlencode "maxResults=100")" ||
  fail "Could not reach Jira at ${JIRA_BASE_URL} (network error) during the search."

if [ "$code" != "200" ]; then
  reason="$(jq -r '((.errorMessages // []) + ((.errors // {}) | to_entries | map(.value))) | join("; ")' "$work/search.json" 2>/dev/null || true)"
  fail "Jira search failed: GET /rest/api/3/search/jql returned HTTP ${code}. JQL: ${jql}. Jira said: ${reason:-no details}."
fi

if ! jq -e '.issues | type == "array"' "$work/search.json" >/dev/null 2>&1; then
  fail "Jira search returned HTTP 200 but the response has no issues array; refusing to guess. JQL: ${jql}"
fi

count="$(jq '.issues | length' "$work/search.json")"
more="$(jq -r 'if .isLast == false then "yes" else "no" end' "$work/search.json")"

# --- 4. Report and decide -------------------------------------------------
{
  echo "## Jira gate"
  echo
  echo "Logged in to Jira as **${display_name}**."
  echo
  echo "JQL: \`${jql}\`"
  echo
  if [ "$count" -gt 0 ]; then
    echo "Found **${count}** ticket(s) in project \`${JIRA_PROJECT}\` with label \`${JIRA_LABEL}\` in status \`${JIRA_STATUS}\`:"
    echo
    jq -r --arg base "$JIRA_BASE_URL" \
      '.issues[] | "- [\(.key)](\($base)/browse/\(.key)): \(.fields.summary)"' \
      "$work/search.json"
    if [ "$more" = "yes" ]; then
      echo
      echo "_More tickets match than are listed here (first 100 shown)._"
    fi
    echo
    echo "**Regression will run.**"
  else
    echo "No tickets in project \`${JIRA_PROJECT}\` with label \`${JIRA_LABEL}\` in status \`${JIRA_STATUS}\`."
    echo
    echo "**Regression is skipped** (nothing to verify this week)."
  fi
} >> "$SUMMARY"

keys="$(jq -r '[.issues[].key] | join(",")' "$work/search.json")"
{
  if [ "$count" -gt 0 ]; then echo "run_regression=true"; else echo "run_regression=false"; fi
  echo "ticket_count=${count}"
  echo "tickets=${keys}"
} >> "$OUTPUT"

echo "Tickets found: ${count}${keys:+ (${keys})}"
