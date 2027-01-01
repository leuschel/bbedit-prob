#!/bin/bash
# Show diagrams of the front BBEdit document in a BBEdit preview window. The diagrams are created by probcli and Graphviz.
# "make install" turns this file into one BBEdit script per mode, replacing the next line.
MODE="structure"
# structure: machine hierarchy etc.;  enabling: the enabling of operations, which can take long
# states: the first states of the state space;  visb: VisB visualisation of a trace
MAX_STATES="${MAX_STATES:-50}"
VISB_STEPS="${VISB_STEPS:-10}"     # length of the random animation if there is no trace
#
# Outside of BBEdit: prob_diagrams.sh FILE [structure|enabling|states|visb] prints the path of an HTML file with the diagrams

FILE="${1:-$BB_DOC_PATH}"
MODE="${2:-$MODE}"
case "$MODE" in
    enabling) LIMIT=120 ;;
    *) LIMIT=20 ;;
esac
TIMEOUT="${DIAGRAM_TIMEOUT:-$LIMIT}"   # seconds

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

[ -n "$FILE" ] || fail "Please save the document first: ProB reads the file on disk."
case "$FILE" in
    *.pl|*.pro|*.plt) fail "This script is for B, TLA+, CSP and Z models, not for Prolog programs." ;;
esac

# BBEdit does not inherit the PATH of the shell
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:/opt/local/bin:/Applications/ProB.app/Contents/Resources"
export PATH
PROBCLI="${PROBCLI:-$(command -v probcli)}"
[ -x "$PROBCLI" ] || fail "Could not find probcli. Install ProB.app in /Applications or use: brew install hhu-stups/prob/prob"
DOT="${DOT:-$(command -v dot)}"
[ -x "$DOT" ] || [ "$MODE" = visb ] || fail "Could not find dot. Install Graphviz, e.g., with: brew install graphviz"

if [ -n "$BB_DOC_PATH" ] && [ -z "$1" ]; then
    osascript >/dev/null 2>&1 <<'OSA'
with timeout of 5 seconds
    tell application "BBEdit"
        if modified of text document 1 then save text document 1
    end tell
end timeout
OSA
fi

# The same file is used again for the same machine, so that an open preview window is updated.
NAME="${FILE##*/}"
OUT="${TMPDIR:-/tmp}/bbedit-prob-diagrams"
ID=$(printf '%s' "$FILE" | cksum | cut -d ' ' -f 1)
mkdir -p "$OUT" || fail "Could not create the folder $OUT"
ARGUMENT="$1"
HTML="$OUT/$NAME-$MODE-$ID.html"
WORK=$(mktemp -d "$OUT/work.XXXXXX") || fail "Could not write to $OUT"
trap 'rm -rf "$WORK"' EXIT

# limited LOG COMMAND...: run a command and stop it with all its processes after the timeout
limited() {
    perl -e '
        use POSIX ":sys_wait_h"; my ($limit, $log, @command) = @ARGV;
        my $pid = fork // exit 1;
        if (!$pid) { setpgrp(0, 0); open(STDOUT, ">", $log); open(STDERR, ">&STDOUT"); open(STDIN, "<", "/dev/null"); exec @command; exit 127 }
        $SIG{TERM} = sub { kill("KILL", -$pid); exit 1 };
        my $end = time + $limit;
        while (waitpid($pid, WNOHANG) == 0) {
            if (time >= $end) { kill("KILL", -$pid); waitpid($pid, 0); open(my $h, ">>", $log); print $h "TIMEOUT\n"; exit 124 }
            select(undef, undef, undef, 0.05) }
        exit($? >> 8 || ($? ? 1 : 0))' "$TIMEOUT" "$@"
}

show() {
    if [ -n "$ARGUMENT" ]; then
        echo "$HTML"
    else
        BBEDIT=$(command -v bbedit || echo /Applications/BBEdit.app/Contents/Helpers/bbedit_tool)
        "$BBEDIT" --preview "$HTML" || fail "BBEdit could not show $HTML"
    fi
}

no_result() {
    if grep -q '^TIMEOUT' "$WORK/main.log"; then fail "ProB did not finish within $TIMEOUT seconds."; fi
    fail "ProB could not create $1 for $NAME: $(grep '^! ' "$WORK/main.log" | grep -v -e '\*\*\*' -e 'An error occurred' | head -3 | cut -c 3-300 | tr '\n' ' ')
Use the script Check with ProB to see all problems."
}

# ProB creates an HTML page with the visualisation of all states of the trace
if [ "$MODE" = "visb" ]; then
    TRACE="${FILE%.*}.prob2trace"
    # the initial state is shown if the trace or animation takes too long
    limited "$WORK/init.log" "$PROBCLI" "$FILE" -init -visb "" "$WORK/init.html" &
    if [ -f "$TRACE" ]; then
        limited "$WORK/main.log" "$PROBCLI" "$FILE" -trace_replay json "$TRACE" -visb "" "$WORK/main.html"
        NOTE="Trace ${TRACE##*/}"
        if ! grep -q 'Perfect replay possible' "$WORK/main.log"; then NOTE="$NOTE (it does not fit this machine completely)"; fi
    else
        limited "$WORK/main.log" "$PROBCLI" "$FILE" -animate "$VISB_STEPS" -visb "" "$WORK/main.html"
        NOTE="Random animation with at most $VISB_STEPS steps. To show a trace instead, save it as ${TRACE##*/}"
    fi
    RESULT="$WORK/main.html"
    if [ ! -s "$RESULT" ] || grep -q '^TIMEOUT' "$WORK/main.log"; then
        wait
        RESULT="$WORK/init.html"
        NOTE="Initial state. The trace or animation could not be shown$(grep -q '^TIMEOUT' "$WORK/main.log" && echo " within $TIMEOUT seconds")."
    else
        # not needed any more
        pkill -P $! 2>/dev/null
        wait 2>/dev/null
    fi
    if grep -q 'No VisB JSON file is specified' "$WORK/main.log" "$WORK/init.log"; then
        fail "$NAME has no VisB visualisation: it contains no definition VISB_JSON_FILE or VISB_SVG_OBJECTS."
    fi
    [ -s "$RESULT" ] || no_result "the visualisation"
    NAME="$NAME" NOTE="$NOTE" perl -pe '
        sub escape { my $s = shift; $s =~ s/&/&amp;/g; $s =~ s/</&lt;/g; $s =~ s/>/&gt;/g; $s }
        if (!$done && s/<body>/"<body><p style=\"font: 13px -apple-system, sans-serif; margin: 6px\"><b>" . escape($ENV{NAME}) . "<\/b> " . escape($ENV{NOTE}) . "<\/p>"/e) { $done = 1 }
        ' "$RESULT" > "$WORK/page.html" && mv -f "$WORK/page.html" "$HTML" || fail "Could not write $HTML"
    show
    exit 0
fi

if [ "$MODE" = "states" ]; then
    KINDS="state_space"
    limited "$WORK/main.log" "$PROBCLI" "$FILE" -mc "$MAX_STATES" -nodead -noinv -noass -dot state_space "$WORK/state_space.dot"
elif [ "$MODE" = "enabling" ]; then
    KINDS="enable_graph"
    limited "$WORK/main.log" "$PROBCLI" "$FILE" -dot enable_graph "$WORK/enable_graph.dot"
else
    KINDS="machine_hierarchy operations variable_modification_graph definitions"
    case "$FILE" in
        # this diagram is only available after the initialisation
        *.rmch) KINDS="rule_dependency_graph $KINDS"
            limited "$WORK/rule_dependency_graph.log" "$PROBCLI" "$FILE" -init \
                -dot rule_dependency_graph "$WORK/rule_dependency_graph.dot" & ;;
    esac
    limited "$WORK/main.log" "$PROBCLI" "$FILE" \
        -dot machine_hierarchy "$WORK/machine_hierarchy.dot" -dot operations "$WORK/operations.dot" \
        -dot variable_modification_graph "$WORK/variable_modification_graph.dot" -dot definitions "$WORK/definitions.dot"
fi
wait
for KIND in $KINDS; do
    [ -s "$WORK/$KIND.dot" ] && limited "$WORK/$KIND.dot.log" "$DOT" -Tsvg "$WORK/$KIND.dot" -o "$WORK/$KIND.svg" &
done
wait

if ! ls "$WORK"/*.svg >/dev/null 2>&1; then
    no_result "diagrams"
fi

WORK="$WORK" KINDS="$KINDS" NAME="$NAME" MAX_STATES="$MAX_STATES" TIMEOUT="$TIMEOUT" perl -e '
    use strict; use warnings;
    my %title = (machine_hierarchy => "Machine hierarchy", operations => "Operation calls", definitions => "Definitions",
        variable_modification_graph => "Variables read and written", enable_graph => "Enabling of operations",
        rule_dependency_graph => "Rules and computations", state_space => "State space");
    my %text = (enable_graph => "Which operation can enable or disable which other operation",
        state_space => "At most $ENV{MAX_STATES} states are explored; the invariant is not checked.");
    sub escape { my $s = shift; $s =~ s/&/&amp;/g; $s =~ s/</&lt;/g; $s =~ s/>/&gt;/g; $s =~ s/"/&quot;/g; $s }
    sub content { open(my $h, "<", $_[0]) or return ""; local $/; my $s = <$h>; $s // "" }
    my ($nav, $body) = ("", "");
    for my $kind (split / /, $ENV{KINDS}) {
        my $svg = content("$ENV{WORK}/$kind.svg");
        my $dot = content("$ENV{WORK}/$kind.dot");
        my $late = (content("$ENV{WORK}/$kind.log") . content("$ENV{WORK}/$kind.dot.log")) =~ /^TIMEOUT/m;
        my $note = "";
        if ($svg eq "") { $note = $late ? "Not finished within $ENV{TIMEOUT} seconds." : "ProB could not create this diagram." }
        elsif ($svg !~ /class="node"/) { $svg = ""; $note = "Nothing to show for this machine." }
        $svg =~ s/^.*?(?=<svg)//s;
        # the identifiers are only unique within a diagram
        $svg =~ s/\b(id|xlink:href)="(#?)/$1="$2$kind-/g if $svg !~ /xlink:href="[^#]/; $svg =~ s/url\(#/url(#$kind-/g;
        $nav .= "<a href=\"#$kind\">$title{$kind}</a> ";
        $body .= "<section id=\"$kind\"><h2>$title{$kind}</h2>" . ($text{$kind} ? "<p>$text{$kind}</p>" : "") .
            ($note ? "<p class=\"note\">$note</p>" : "<div class=\"diagram\">$svg</div>") . "</section>\n" }
    my $name = escape($ENV{NAME});
    print <<"HTML";
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>$name</title>
<style>
body { font: 14px -apple-system, Helvetica, sans-serif; margin: 0; color: #222; background: #fff }
header { position: sticky; top: 0; background: #f6f6f6; border-bottom: 1px solid #ccc; padding: 8px 16px; z-index: 1 }
header b { margin-right: 12px } header a { margin-right: 10px; color: #06c; text-decoration: none; white-space: nowrap }
header label { margin-left: 12px; white-space: nowrap }
section { padding: 4px 16px 16px; scroll-margin-top: 44px } h2 { font-size: 16px } .note { color: #777 }
.diagram { overflow: auto; border: 1px solid #ddd; padding: 8px } .diagram svg { display: block; max-width: 100%; height: auto }
#full:checked ~ main .diagram svg { max-width: none }
\@media print { header { display: none } .diagram { border: 0 } }
</style></head>
<body><input type="checkbox" id="full" hidden>
<header><b>$name</b>$nav<label for="full"><u>Fit / full size</u></label></header>
<main>$body</main>
</body></html>
HTML
' > "$WORK/page.html" && mv -f "$WORK/page.html" "$HTML" || fail "Could not write $HTML"

show
