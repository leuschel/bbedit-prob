#!/bin/bash
# Model check the front BBEdit document with probcli. If an error is found, show it in a BBEdit results window together with
# the steps that lead to it. The operations of the machine are executed.
#
# Outside of BBEdit: prob_modelcheck.sh FILE prints the results as file:line:column: kind: message
# and exits with 0 if no error was found, even if not all states could be visited, otherwise with 1.
# Set PROBCLI to use a specific probcli and MC_TIMEOUT to change the time limit.

FILE="${1:-$BB_DOC_PATH}"
TIMEOUT="${MC_TIMEOUT:-60}"     # seconds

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
[ -f "$FILE" ] || fail "File not found: $FILE"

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

WORK=$(mktemp -d "${TMPDIR:-/tmp}/prob_modelcheck.XXXXXX") || fail "Could not create a temporary folder."
trap 'rm -rf "$WORK"' EXIT

# Rules machines end when all rules have been executed, and machines without operations after the initialisation:
# this is not a deadlock.
OPTIONS=()
HISTORY=(-his "$WORK/trace.json" -his_option json)
case "$FILE" in
    *.rmch) OPTIONS=(-nodead) ;;
    *.csp|*.cspm) HISTORY=() ;;     # the trace cannot be written in this format
    *.mch|*.ref|*.imp|*.sys)
        perl -0777 -ne 's{/\*.*?\*/|//[^\n]*|"[^"\n]*"}{ }gs; exit(/\b(?:OPERATIONS|LOCAL_OPERATIONS|EVENTS|PROMOTES|EXTENDS)\b/ ? 0 : 1)' "$FILE" \
            || OPTIONS=(-nodead) ;;
esac

# ProB stops by itself after the time limit. If it does not, e.g., while it loads the machine, it is stopped with all its
# processes a bit later.
perl -e '
    use POSIX ":sys_wait_h"; my ($limit, $log, @command) = @ARGV;
    my $pid = fork // exit 1;
    if (!$pid) { setpgrp(0, 0); open(STDOUT, ">", $log); open(STDERR, ">&STDOUT"); open(STDIN, "<", "/dev/null"); exec @command; exit 127 }
    $SIG{$_} = sub { kill("KILL", -$pid); exit 1 } for qw(TERM INT HUP);
    my $end = time + $limit;
    while (waitpid($pid, WNOHANG) == 0) {
        if (time >= $end) { kill("KILL", -$pid); waitpid($pid, 0); open(my $h, ">>", $log); print $h "\nTIMEOUT\n"; exit 124 }
        select(undef, undef, undef, 0.05) }
    exit($? >> 8 || ($? ? 1 : 0))' $((TIMEOUT + 20)) "$WORK/log" \
    "$PROBCLI" "$FILE" -model_check -global_time_out $((TIMEOUT * 1000)) ${OPTIONS[@]+"${OPTIONS[@]}"} ${HISTORY[@]+"${HISTORY[@]}"}
STATUS=$?

# The first line of the result is the summary, the others are the problems and the steps of the trace.
# Columns start at 0 in ProB and at 1 in BBEdit.
RESULT=$(DOC="$FILE" STATUS=$STATUS TIMEOUT="$TIMEOUT" perl -e '
    use strict; use warnings; use JSON::PP;
    my ($doc, $work) = ($ENV{DOC}, $ARGV[0]);
    my ($folder) = $doc =~ m{^(.*)/[^/]*$}; $folder = "." if !defined $folder;
    sub content { open(my $h, "<:raw", $_[0]) or return ""; local $/; my $s = <$h>; $s // "" }
    sub short { my ($s, $n) = @_; $s =~ s/\s+/ /g; $s =~ s/^ | $//g;
        utf8::decode($s); $s = substr($s, 0, $n) . "..." if length $s > $n; utf8::encode($s); $s }
    my $log = content("$work/log"); $log =~ s/\e\[[0-9;]*m//g; $log =~ s/\r//g;
    my (@rows, %seen);
    sub row { my ($file, $line, $column, $kind, $text) = @_;
        my $row = "$file:$line:$column: $kind: " . short($text, 600); push @rows, $row if !$seen{$row}++ }

    # the files of the machine in its folder, in order to find operations
    my (%text, @files);
    my @todo = ($doc);
    while (defined(my $f = shift @todo) && @files < 100) {
        next if defined $text{$f};
        my $t = content($f); push @files, $f;
        # comments and strings are replaced by white space, so that the positions do not change
        $t =~ s{(/\*.*?(?:\*/|\z)|//[^\n]*|\(\*.*?\*\)|\\\*[^\n]*|"[^"\n]*")}{(my $c = $1) =~ s/[^\n]/ /g; $c}ges if $doc =~ /\.tla$/;
        $t =~ s{(/\*.*?(?:\*/|\z)|//[^\n]*|"[^"\n]*")}{(my $c = $1) =~ s/[^\n]/ /g; $c}ges if $doc !~ /\.tla$/;
        $text{$f} = $t;
        next if $doc !~ /\.(?:mch|ref|imp|sys|rmch)$/;
        my %word; my @words = grep { !$word{$_}++ } $t =~ /\b([A-Za-z]\w*)\b/g;
        for my $w (@words) { for (qw(mch ref imp sys rmch)) { push @todo, "$folder/$w.$_" if -f "$folder/$w.$_" } }
    }
    sub place { my ($name) = @_;    # file, line and column of an operation
        my $b = $doc =~ /\.(?:mch|ref|imp|sys|rmch)$/;
        my $re = $name eq q($setup_constants) ? qr/\b(PROPERTIES|AXIOMS)\b/
            : $name eq q($initialise_machine) ? qr/\b(INITIALI[SZ]ATION|Init)\b/
            : do { (my $n = $name) =~ s/^.*\.//; qr/^[ \t;]*(?:(?:RULE|COMPUTATION|EVENT)\s+|[\w, \t]+<--\s*)?(\Q$n\E)(?!\w)(?=\s*(?:\([^)]*\)\s*)?=|\s+(?:BODY|ERROR_TYPES|DEPENDS_ON|ACTIVATION|CLASSIFICATION|TAGS|RULEID|REPLACES|DEFINE)\b)/m };
        for my $f (@files) {
            my $t = $text{$f}; my $offset = 0;
            if ($b && $name !~ /^\$/) { $t =~ /\b(?:OPERATIONS|EVENTS)\b/ or next; $offset = $+[0] }
            pos($t) = $offset;
            next if $t !~ /$re/g;
            my $before = substr($t, 0, $-[1]);
            return ($f, 1 + ($before =~ tr/\n//), 1 + length($before) - (rindex($before, "\n") + 1));
        }
        return ($doc, 1, 1) }
    sub file { my ($name) = @_;     # ProB only gives the name of an included file
        return $doc if !defined $name || $name eq "";
        return $name if $name =~ m{^/};
        for (@files) { return $_ if m{(?:^|/)\Q$name\E$} }
        return -f "$folder/$name" ? "$folder/$name" : $doc }

    my ($states) = $log =~ /^States analysed: (\d+)/m;
    ($states) = $log =~ /^ States: \d+ \((\d+) processed/m if !defined $states;
    my $counted = $states ? " ($states state" . ($states == 1 ? "" : "s") . " visited)" : "";
    my ($found) = $log =~ /^\*\*\* COUNTER EXAMPLE FOUND \*\*\*\s*\n\s*(\S[^\n]*)/m;
    my $goal = defined $found && $found eq "goal_found";
    my ($trace, @steps) = (content("$work/trace.json"));
    @steps = @{ (eval { decode_json($trace) } || {})->{transitionList} || [] };

    # the violated parts of the invariant
    while ($log =~ /^\*\*\* Invariant \d+ (?:\(([^)\n]*)\) )?is (\w+) \(in state[^)\n]*\):\n(.*?)(?=\n\s*\n|\n\*\*\*|\n!|\z)/msg) {
        my ($span, $value, $predicate) = ($1 // "", $2, $3);
        my ($line) = $span =~ /Line:(\d+)/; my ($column) = $span =~ /Col:(\d+)/; my ($name) = $span =~ /File:(.*)$/;
        row(file($name), $line || 1, defined $column ? $column + 1 : 1, "error",
            "invariant " . ($value eq "false" ? "violated" : "could not be evaluated") . ": $predicate");
    }
    # messages of the form
    #   ! An error occurred in state 3: well_definedness_error !
    #   ! division by zero
    #   ! Line: 6 Column: 44 until Line: 6 Column: 49 in file: /path/M.mch within call stack:
    my ($kind, @message, $incomplete);
    my $flush = sub { my ($file, $line, $column) = @_;
        # messages are not errors, but this is how ProB reports assertions
        if (($kind // "") eq "message") { $kind = "@message" =~ /^ASSERTION \d+ is (false|UNKNOWN)/ ? ($1 eq "false" ? "error" : "warning") : "note" }
        row($file || $doc, $line || 1, $column || 1, $kind, join " ", @message) if $kind && @message; undef $kind; @message = () };
    for (split /\n/, $log) {
        $incomplete = 1 if /Not all states examined|model_check_incomplete/;
        if (/^! An? (?:internal )?error occurred/) { $flush->(); $kind = "error" }
        elsif (/^! Message \(source/) { $flush->(); $kind = "message" }
        elsif (/^! A warning occurred(?:.*source: (\w+))?/) { $flush->(); $kind = ($1 // "") eq "model_check_incomplete" ? undef : "warning" }
        elsif (/^! \*\*\* |^! Total Errors:|^Found "|^Loading specification |^\*\*\* |^%|^(?:Model checking|States analysed|Transitions fired|Coverage|Writing|ALL OPERATIONS)\b/i) { $flush->() }
        elsif (!$kind) { }
        elsif (/^! Line: (\d+) Column: (\d+)(?:.*? in file: (.*?)(?: within .*)?)?$/) { $flush->(defined $3 ? file($3) : $doc, $1, $2 + 1) }
        elsif (/^!\s+CONTEXT:/) { }
        elsif (/^! ?(.*\S)/) { push @message, $1 }
        elsif (/\S/) { push @message, $_ if @message < 10 }
        else { }
    }
    $flush->();

    my $finished = $log =~ /^No counter example found/m;
    my $summary; my $code = 0;
    if (defined $found) {
        my %text = (deadlock => "deadlock: no operation is enabled", goal_found => "GOAL found", invariant_violation => "invariant violated",
            assertion_violation => "ASSERTIONS violated");
        my $text = $text{$found} || "error found: $found";
        if ($found eq "deadlock" && !@steps && $log !~ /^ 1/m) {
            $text = "the machine has no initial state: " . ($log =~ /SETUP_CONSTANTS/ ? "no constants satisfy the PROPERTIES" : "the INITIALISATION is not possible");
            row(place($log =~ /SETUP_CONSTANTS/ ? q($setup_constants) : q($initialise_machine)), "error", $text);
        }
        elsif ($found eq "deadlock" || $goal) { row(place(@steps ? $steps[-1]{name} : q($initialise_machine)), $goal ? "note" : "error", $text . (@steps ? " after step " . @steps : "")) }
        elsif (!grep { / error: / } @rows) { row($doc, 1, 1, "error", $text) }
        # an error that stops the search is shown before others
        @rows = ((grep { / error: (?:invariant|deadlock|the machine)/ || / note: GOAL/ } @rows), grep { !(/ error: (?:invariant|deadlock|the machine)/ || / note: GOAL/) } @rows);
        $summary = "$text$counted"; $code = 1 if !$goal;
    }
    elsif ($log =~ /^TIMEOUT$/m) { $summary = "ProB did not finish within $ENV{TIMEOUT} seconds"; row($doc, 1, 1, "error", $summary); $code = 1 }
    elsif ($finished && !grep { / error: / } @rows) {
        $summary = "No error found, all " . ($states // "") . " states visited";
        $summary .= ", but not all transitions were computed" if $log =~ /not all transitions were computed/;
    }
    elsif ($finished) { $code = 1; $summary = "All " . ($states // "") . " states visited without finding a counterexample, but ProB reported errors" }
    elsif ($incomplete && !grep { / error: / } @rows) { $summary = "No error found in the first " . ($states // "") . " states. There are more: the search was stopped after $ENV{TIMEOUT} seconds" }
    else {
        $code = 1; $summary = "the machine could not be checked";
        row($doc, 1, 1, "error", "probcli failed (exit code $ENV{STATUS}): " . join " ", grep { /\S/ } (split /\n/, $log)[-4 .. -1]) if !grep { / error: / } @rows;
    }
    # the trace
    my $first = @steps > 50 ? @steps - 49 : 1;
    if (@steps) {
        @rows = map { $_ } @rows;
        push @rows, "$doc:1:1: note: ... " . ($first - 1) . " steps are not shown" if $first > 1;
        for my $i ($first .. @steps) {
            my $s = $steps[$i - 1]; my $name = $s->{name};
            my ($params, $results, $state) = map { $s->{$_} || {} } qw(params results destState);
            my $value = sub { my ($k, $v) = @_; utf8::encode($k); $v = "" if !defined $v; utf8::encode($v); "$k=" . short($v, 80) };
            my $call = $name eq q($setup_constants) ? "SETUP_CONSTANTS" : $name eq q($initialise_machine) ? "INITIALISATION" : $name;
            utf8::encode($call);
            $call .= "(" . join(", ", map { $value->($_, $params->{$_}) } sort keys %$params) . ")" if %$params;
            $call = join(", ", map { $value->($_, $results->{$_}) } sort keys %$results) . " <-- $call" if %$results;
            my $row = join(":", place($name)) . ": note: step $i: $call" . (%$state ? "   " . join(", ", map { $value->($_, $state->{$_}) } sort keys %$state) : "");
            push @rows, $row;
        }
    }
    elsif (defined $found) {
        my ($text) = $log =~ /^\*\*\* TRACE \(length=\d+\):\n((?: +\d.*\n)*)/m;
        push @rows, "$doc:1:1: note: step " . short($_, 400) for grep { /\S/ } split /\n/, $text // "";
    }
    print "$code $summary\n", map { "$_\n" } @rows;
' "$WORK")
[ -n "$RESULT" ] || fail "The result of probcli could not be read."
SUMMARY="${RESULT%%$'\n'*}"
CODE="${SUMMARY%% *}"
SUMMARY="${SUMMARY#* }"
ROWS=
case "$RESULT" in *$'\n'*) ROWS="${RESULT#*$'\n'}" ;; esac

if [ -n "$1" ]; then
    [ -z "$ROWS" ] || printf '%s\n' "$ROWS"
    echo "${FILE##*/}: $SUMMARY" >&2
    exit "$CODE"
elif [ -n "$ROWS" ]; then
    BBRESULTS=$(command -v bbresults || echo /Applications/BBEdit.app/Contents/Helpers/bbresults)
    [ "$CODE" = 0 ] && ROWS="$FILE:1:1: note: $SUMMARY
$ROWS"
    printf '%s\n' "$ROWS" | "$BBRESULTS" --pattern gcc
else
    osascript - "${FILE##*/}: $SUMMARY" >/dev/null <<'OSA'
on run argv
    tell application "BBEdit" to display dialog (item 1 of argv) with title "ProB" buttons {"OK"} default button 1 giving up after 10
end run
OSA
fi
