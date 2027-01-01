#!/bin/bash
# Evaluate the selected B expression or predicate of the front BBEdit document with probcli, and show its value or a solution
# for its free variables. Constants and variables of the machine have their values in the initial state.
# If nothing is selected, BBEdit asks for an expression.
#
# Outside of BBEdit: prob_eval.sh FILE EXPRESSION prints the result
# Set PROBCLI to use a specific probcli and EVAL_TIMEOUT to change the time limit.

FILE="${1:-$BB_DOC_PATH}"
TIMEOUT="${EVAL_TIMEOUT:-30}"     # seconds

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

[ -n "$FILE" ] || fail "Please save the document first: ProB loads the file on disk."
case "$FILE" in
    *.pl|*.pro|*.plt) fail "This script is for B models, not for Prolog programs." ;;
    *.csp|*.cspm) fail "This script is for B models, not for CSP." ;;
esac
[ -f "$FILE" ] || fail "File not found: $FILE"

# BBEdit does not inherit the PATH of the shell
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:/Applications/ProB.app/Contents/Resources"
export PATH
PROBCLI="${PROBCLI:-$(command -v probcli)}"
[ -x "$PROBCLI" ] || fail "Could not find probcli. Install ProB.app in /Applications or use: brew install hhu-stups/prob/prob"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/prob_eval.XXXXXX") || fail "Could not create a temporary folder."
trap 'rm -rf "$WORK"' EXIT

if [ -n "$1" ]; then
    [ -n "$2" ] || fail "Usage: prob_eval.sh FILE EXPRESSION"
    printf '%s' "$2" >"$WORK/selection"
else
    # Save unsaved changes, as ProB loads the file, and get the selection. The result starts with "+" if something is
    # selected and otherwise with "-", followed by the line up to the insertion point, a tab and the rest of the line.
    osascript >"$WORK/selection" 2>"$WORK/error" <<'OSA'
with timeout of 10 seconds
    tell application "BBEdit"
        set d to text document 1
        if modified of d then save d
        set s to selection of text of d
        set c to (contents of s) as text
        if c is not "" then return "+" & c
        set l to startLine of s
        set t to (contents of line l of text of d) as text
        set k to (characterOffset of s) - (characterOffset of line l of text of d)
        if k > (length of t) then set k to length of t
        if k < 1 then return "-" & tab & t
        if k = (length of t) then return "-" & t & tab
        return "-" & (text 1 thru k of t) & tab & (text (k + 1) thru -1 of t)
    end tell
end timeout
OSA
    [ -s "$WORK/selection" ] || fail "Could not read the document: $(cat "$WORK/error")"
    if [ "$(head -c 1 "$WORK/selection")" = "-" ]; then
        WORD=$(perl -CS -0777 -ne '
            s/^-//; my ($a, $b) = split /\t(?=[^\t]*\z)/, $_, 2; $b = "" if !defined $b;
            my ($v) = $a =~ /(\w*)\z/; my ($w) = $b =~ /\A(\w*)/; print "$v$w" if "$v$w" =~ /^[^\W\d]/' "$WORK/selection")
        osascript - "$WORD" >"$WORK/selection" 2>/dev/null <<'OSA' || exit 0
on run argv
    with timeout of 3600 seconds
        tell application "BBEdit" to return "+" & text returned of (display dialog "Expression or predicate to evaluate in the initial state:" default answer (item 1 of argv) with title "ProB" buttons {"Cancel", "Evaluate"} default button 2 cancel button 1)
    end timeout
end run
OSA
    fi
    perl -pi -e 's/^\+// if $. == 1' "$WORK/selection"
fi

# Operators before and after the selection, e.g., the & between two conjuncts, are ignored
perl -CSD -0777 -ne '
    s/\r\n?/\n/g;
    my $space = qr{(?:\s|/\*.*?\*/|//[^\n]*(?:\n|\z))}s;
    my $operator = qr{(?:&|\x{2227}|\x{2228}|\bor\b|<=>|=>|\x{21D2}|\x{21D4}|;|,|==|:=|\bTHEN\b|\bDO\b)};
    s/\A(?:$space|$operator)+//;
    1 while s/$operator$space*\z// || s/\s+\z//;
    print' "$WORK/selection" >"$WORK/formula" || fail "Could not read the selection."
[ -s "$WORK/formula" ] || fail "There is no expression or predicate in the selection."

perl -e '
    use POSIX ":sys_wait_h"; my ($limit, $log, @command) = @ARGV;
    my $pid = fork // exit 1;
    if (!$pid) { setpgrp(0, 0); open(STDOUT, ">", $log); open(STDERR, ">&STDOUT"); open(STDIN, "<", "/dev/null"); exec @command; exit 127 }
    $SIG{$_} = sub { kill("KILL", -$pid); exit 1 } for qw(TERM INT HUP);
    my $end = time + $limit;
    while (waitpid($pid, WNOHANG) == 0) {
        if (time >= $end) { kill("KILL", -$pid); waitpid($pid, 0); open(my $h, ">>", $log); print $h "\nTIMEOUT\n"; exit 124 }
        select(undef, undef, undef, 0.05) }
    exit($? >> 8 || ($? ? 1 : 0))' "$TIMEOUT" "$WORK/log" \
    "$PROBCLI" "$FILE" -init -his "$WORK/state.json" -his_option json -eval_file "$WORK/formula"

# The first line of the result is 0 if there is a value and 1 otherwise
TIMEOUT="$TIMEOUT" perl -e '
    use strict; use warnings; use JSON::PP; use utf8;
    binmode STDOUT, ":encoding(UTF-8)";
    my $work = $ARGV[0];
    sub content { open(my $h, "<:raw", $_[0]) or return ""; local $/; my $s = <$h>; $s = "" if !defined $s; utf8::decode($s); $s }
    my $log = content("$work/log"); $log =~ s/\e\[[0-9;]*m//g; $log =~ s/\r//g;
    my $formula = content("$work/formula");
    my $json = content("$work/state.json"); utf8::encode($json);
    my %state;
    for (@{ (eval { decode_json($json) } || {})->{transitionList} || [] }) { my $d = $_->{destState} || {}; $state{$_} = $d->{$_} for keys %$d }

    # the texts of the error messages
    my (@problems, %once, $inside);
    for (split /\n/, $log) {
        if (/^! .*(?:error|warning) occurr?ed(?!\W*\*\*\*)/) { $inside = 1; next }
        if (/^! \*\*\*|^! Total Errors/) { $inside = 2; next }      # followed by the internal name of the error
        if (!/^!/) { next }
        next if /^! (?:Line: |Eval from file|Eval string|eval_|Processing or loading|expecting: EOF$|\/)/ || /^! +CONTEXT/;
        if (($inside || 0) == 2 && /^! \w+(?:\(.*\))?$/) { next }
        push @problems, $1 if /^! +(.*\S)/ && !$once{$1}++;
    }
    my $problems = join " ", @problems[0 .. ($#problems < 2 ? $#problems : 2)];
    $problems =~ s/\Q$work\E\/?//g;
    # a long list of what could follow
    $problems = "it is not a complete expression or predicate" if $problems =~ /^expecting: /;

    my ($code, $text) = (0, "");
    my ($output) = $log =~ /^Solving \S+ with default\n(.*?)(?=^Evaluation results:|\z)/ms;
    my ($value) = defined $output ? $output =~ /^Expression Value = *\n?(.*?)\s*\z/ms : ();
    if ($log =~ /^TIMEOUT$/m) { ($code, $text) = (1, "ProB did not finish within $ENV{TIMEOUT} seconds.") }
    elsif (!defined $output) {
        $code = 1;
        $text = $log =~ /setup_constants_fails/ ? "There are no constants that satisfy the PROPERTIES."
            : "ProB could not load or initialise the machine: $problems\nUse the script Check with ProB to see all problems.";
    }
    elsif (defined $value && $value ne "") { $text = "= $value" }
    elsif ($output =~ /^((?:(Existentially|Universally) Quantified )?Predicate(?: over (.*?))? is (\w+))[^\n]*(.*)\z/ms) {
        my ($kind, $over, $truth, $rest) = (defined $2 ? $2 : "", $3, $4, $5);
        # free variables or a quantifier in the formula itself
        my $free = $kind eq "Existentially" && $formula !~ /\A[\s(]*(?:#|\x{2203})/;
        my @rest = grep { /\S/ && !/^(?:###|%| \d+: | \(Line:)/ } split /\n/, $rest;
        s/^\s+/  / for @rest;
        $text = $free && $truth eq "TRUE" ? "can be satisfied" : $free && $truth eq "FALSE" ? "has no solution for $over" : "is $truth";
        $text .= "\n" . join("\n", @rest) if @rest;
    }
    else {
        $code = 1;
        $text = "could not be evaluated: " . ($problems ne "" ? $problems : $output);
        $text .= "\nAn expression can only contain the sets, constants, variables and definitions of the machine. In a predicate, ProB looks for values of other identifiers."
            if $text =~ /Unknown identifier/;
    }
    my $short = sub { my ($s, $n) = @_; length $s > $n ? substr($s, 0, $n) . "..." : $s };
    $text = $short->($formula, 400) . "\n$text" if !$code || $text =~ /^could/;
    if (!$code) {
        my %word = map { $_ => 1 } $formula =~ /\b([^\W\d]\w*)\b/g;
        my @used = grep { $word{$_} && $formula ne $_ } sort keys %state;
        if (@used) { $text .= "\n\nin the initial state with\n" . join("\n", map { "  $_ = " . $short->($state{$_}, 150) } @used) }
        elsif (exists $state{$formula}) { $text .= "\n\nin the initial state" }
    }
    print "$code\n$text\n";
' "$WORK" >"$WORK/result" || fail "The result of probcli could not be read."
CODE=$(head -1 "$WORK/result")
tail -n +2 "$WORK/result" >"$WORK/result.txt"

if [ -n "$1" ]; then
    cat "$WORK/result.txt"
    exit "$CODE"
fi
osascript - "$WORK/result.txt" >/dev/null 2>&1 <<'OSA'
on run argv
    set t to read (POSIX file (item 1 of argv)) as «class utf8»
    with timeout of 3600 seconds
        tell application "BBEdit"
            if (length of t) > 1000 then
                make new text document with properties {contents:t}
            else
                if button returned of (display dialog t with title "ProB" buttons {"Copy", "OK"} default button 2) is "Copy" then set the clipboard to t
            end if
        end tell
    end timeout
end run
OSA
