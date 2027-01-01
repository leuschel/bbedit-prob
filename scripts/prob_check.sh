#!/bin/bash
# Check the front BBEdit document with probcli and show the problems in a BBEdit results window.
# "make package" turns this file into one BBEdit script per check, replacing the next line.
CHECK="-lint"      # -lint: parse, type check and static checks;  -wd-check: well-definedness
# Neither check animates the machine or executes its operations.
#
# Outside of BBEdit: prob_check.sh FILE prints the problems as file:line:column: kind: message
# Set PROBCLI to use a specific probcli.

FILE="${1:-$BB_DOC_PATH}"

fail() {
    if [ -n "$BB_DOC_NAME" ]; then
        osascript - "$1" >/dev/null 2>&1 <<'OSA'
on run argv
    tell application "BBEdit" to display alert "ProB" message (item 1 of argv)
end run
OSA
    fi
    echo "$1" >&2
    exit 1
}

[ -n "$FILE" ] || fail "Please save the document first: ProB checks the file on disk."
case "$FILE" in
    *.pl|*.pro|*.plt) fail "This script is for B, TLA+, CSP and Z models, not for Prolog programs." ;;
esac

# BBEdit does not inherit the PATH of the shell
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:/Applications/ProB.app/Contents/Resources"
export PATH
PROBCLI="${PROBCLI:-$(command -v probcli)}"
[ -x "$PROBCLI" ] || fail "Could not find probcli. Install ProB.app in /Applications or use: brew install hhu-stups/prob/prob"

# Save unsaved changes, so that the positions match the text in the window
if [ -n "$BB_DOC_PATH" ] && [ -z "$1" ]; then
    osascript >/dev/null 2>&1 <<'OSA'
with timeout of 5 seconds
    tell application "BBEdit"
        if modified of text document 1 then save text document 1
    end tell
end timeout
OSA
fi

OUTPUT=$("$PROBCLI" "$CHECK" "$FILE" 2>&1)
STATUS=$?

# probcli prints blocks of the form
#   ! An error occurred (source: type_error) !
#   ! Message, possibly over several lines
#   ! Line: 4 Column: 18 until Line: 4 Column: 21 in file: /path/T.mch
# Columns start at 0 in ProB and at 1 in BBEdit.
RESULTS=$(printf '%s\n' "$OUTPUT" | DOC="$FILE" awk '
    function flush() {
        if (kind != "" && msg != "") print file ":" line ":" col ": " kind ": " msg
        kind = ""; msg = ""
    }
    function start(k) { flush(); kind = k; file = ENVIRON["DOC"]; line = 1; col = 1 }
    /^! An? (internal )?error occurred/ { start("error"); next }
    /^! A warning occurred/             { start("warning"); next }
    /^! \*\*\* |^\*\*\* |^! Total Errors:|^Loading specification / { flush(); next }
    kind == "" { next }
    /^! Line: [0-9]+ Column: [0-9]+/ {
        line = $3; col = $5 + 1
        if (match($0, / in file: /)) {
            file = substr($0, RSTART + RLENGTH)
            sub(/ within .*/, "", file)
        }
        flush(); next
    }
    /^[ \t]*$/ { next }
    { sub(/^! ?/, ""); msg = msg (msg == "" ? "" : " ") $0 }
    END { flush() }')

# never report success if probcli failed in an unexpected way
if [ -z "$RESULTS" ] && { [ $STATUS -ne 0 ] || ! printf '%s\n' "$OUTPUT" | grep -qE 'occurrences|WD Analysis Result'; }; then
    RESULTS="$FILE:1:1: error: probcli failed (exit code $STATUS): $(printf '%s\n' "$OUTPUT" | grep -v '^[[:space:]]*$' | tail -3 | tr '\n' ' ')"
fi

if [ -n "$1" ]; then
    [ -z "$RESULTS" ] || printf '%s\n' "$RESULTS"
elif [ -n "$RESULTS" ]; then
    BBRESULTS=$(command -v bbresults || echo /Applications/BBEdit.app/Contents/Helpers/bbresults)
    printf '%s\n' "$RESULTS" | "$BBRESULTS" --pattern gcc
else
    # not "display notification": macOS hides it unless Script Editor may show notifications
    osascript - "No problems found in ${FILE##*/}" >/dev/null <<'OSA'
on run argv
    tell application "BBEdit" to display dialog (item 1 of argv) with title "ProB" buttons {"OK"} default button 1 giving up after 3
end run
OSA
fi
