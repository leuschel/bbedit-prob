#!/bin/bash
# Load the front BBEdit document with SICStus Prolog and show the problems in a BBEdit results window,
# or run its PlUnit tests and show those that fail.
# Loading executes the directives of the file and of the files it uses.
#
# Outside of BBEdit: sicstus_check.sh FILE [check|tests] prints the problems as file:line:column: kind: message
# Set SICSTUS to use a specific version; by default it is the one in the PATH of your login shell.

MODE="check"                             # replaced by "make install"
MODE="${2:-$MODE}"
FILE="${1:-$BB_DOC_PATH}"
TIMEOUT="${SICSTUS_CHECK_TIMEOUT:-60}"   # seconds
[ "$MODE" = tests ] && TIMEOUT="${SICSTUS_TEST_TIMEOUT:-300}"

fail() {
    if [ -n "$BB_DOC_NAME" ]; then
        osascript - "$1" >/dev/null 2>&1 <<'OSA'
on run argv
    tell application "BBEdit" to display alert "SICStus Prolog" message (item 1 of argv)
end run
OSA
    fi
    echo "$1" >&2
    exit 1
}

[ -n "$FILE" ] || fail "Please save the document first: SICStus loads the file on disk."
case "$FILE" in
    *.pl|*.pro|*.plt) ;;
    *) fail "This script is for Prolog programs (.pl, .pro, .plt)." ;;
esac
[ -f "$FILE" ] || fail "File not found: $FILE"
FILE="$(cd "$(dirname "$FILE")" && pwd -P)/$(basename "$FILE")"

# BBEdit does not inherit the PATH of the shell
if [ -z "$SICSTUS" ]; then
    SICSTUS=$(command -v sicstus || "${SHELL:-/bin/zsh}" -lic 'command -v sicstus' 2>/dev/null </dev/null | grep '^/' | tail -1)
    [ -x "$SICSTUS" ] || SICSTUS=$(ls -d /usr/local/sicstus4.*/bin/sicstus 2>/dev/null | grep -vE 'beta|b[0-9]+/|intel' | sort -V | tail -1)
fi
[ -x "$SICSTUS" ] || fail "Could not find SICStus Prolog. Add sicstus to the PATH of your shell."
SPXREF="$(dirname "$SICSTUS")/spxref"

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

TMP=$(mktemp -d "${TMPDIR:-/tmp}/sicstus_check.XXXXXX") || fail "Could not create a temporary folder."
trap 'rm -rf "$TMP"' EXIT
cd "$(dirname "$FILE")" || fail "Could not open the folder of $FILE"
limited() { perl -e 'alarm shift; exec @ARGV or exit 127' "$TIMEOUT" "$@" </dev/null; }

# A file without module declaration that is included by another file of the same folder is checked as part of that file.
MAIN="$FILE"
BASE="$(basename "$FILE")"
if ! grep -qE '^[[:space:]]*:-[[:space:]]*module\(' "$FILE"; then
    PARENT=$(BASE="$BASE" perl -ne '
        BEGIN { $b = quotemeta $ENV{BASE}; ($s = $ENV{BASE}) =~ s/\.\w+$//; $s = quotemeta $s }
        if (/^\s*:-\s*include\(\s*\x27?(?:$b|$s)\x27?\s*\)/) { print $ARGV; exit }' ./*.pl 2>/dev/null)
    [ -n "$PARENT" ] && MAIN="$(pwd -P)/${PARENT#./}"
fi

# Search paths such as probsrc(...) are usually defined by the main program. Look for a file which defines them in the
# folder of the document and the folders above: .sicstus_check.pl, or pathes.pl as in the sources of ProB.
PATHS=
D="$(pwd -P)"
while [ -z "$PATHS" ]; do
    for f in "$D/.sicstus_check.pl" "$D/pathes.pl" "$D/src/pathes.pl"; do
        [ -f "$f" ] && { PATHS="$f"; break; }
    done
    [ "$D" = / ] && break
    D="$(dirname "$D")"
done
[ "$PATHS" = "$FILE" ] && PATHS=
SPXREF_INIT=()
if [ -n "$PATHS" ]; then
    cat >"$TMP/paths.pl" <<'PROLOG'
:- module(bbedit_paths, []).
save :- prolog_flag(argv, [File]), open(File, write, S),
    format(S, ':- dynamic user:file_search_path/2.~n', []),
    ( user:file_search_path(A, P), ground(A-P), format(S, '~q.~n', [user:file_search_path(A,P)]), fail ; close(S) ).
PROLOG
    limited "$SICSTUS" --noinfo --nologo -l "$PATHS" -l "$TMP/paths.pl" --goal "bbedit_paths:save,halt." \
        -a "$TMP/init.pl" >/dev/null 2>&1
    [ -s "$TMP/init.pl" ] && SPXREF_INIT=(-i "$TMP/init.pl")
fi

show_results() {
    BBRESULTS=$(command -v bbresults || echo /Applications/BBEdit.app/Contents/Helpers/bbresults)
    printf '%s\n' "$1" | "$BBRESULTS" --pattern gcc
}
show_message() {
    osascript - "$1" >/dev/null <<'OSA'
on run argv
    tell application "BBEdit" to display dialog (item 1 of argv) with title "SICStus Prolog" buttons {"OK"} default button 1 giving up after 3
end run
OSA
}

if [ "$MODE" = tests ]; then
    # the tests are in the document or in a file with a similar name
    has_tests() { grep -qE '^[[:space:]]*:-[[:space:]]*begin_tests\(' "$1" 2>/dev/null; }
    TESTS="$FILE"
    if ! has_tests "$FILE"; then
        NAME="${BASE%.*}"
        TESTS=
        for f in "$NAME.plt" "${NAME}_test.pl" "${NAME}_tests.pl" "test_$NAME.pl" "${NAME}_test.plt" "${NAME}_tests.plt"; do
            has_tests "$f" && { TESTS="$(pwd -P)/$f"; break; }
        done
        [ -n "$TESTS" ] || fail "$BASE has no PlUnit tests, and there is no file $NAME.plt, ${NAME}_test.pl, ${NAME}_tests.pl or test_$NAME.pl with tests."
        MAIN="$TESTS"
    fi
    # What has to be done before the tests: the directives in the first file .prolog_tests.pl in the folder of the document
    # or a folder above it; the tests of ProB need startup_prob and some also prob_cli
    SETUP=
    D="$(pwd -P)"
    while :; do
        [ -f "$D/.prolog_tests.pl" ] && { SETUP="$D/.prolog_tests.pl"; break; }
        [ "$D" = / ] && break
        D="$(dirname "$D")"
    done
    if [ -z "$SETUP" ] && [ "${PATHS##*/}" = pathes.pl ] && [ -f "${PATHS%/*}/prob_startup.pl" ]; then
        SETUP="$TMP/prob.pl"
        echo ":- use_module(probsrc(prob_startup), [])." >"$SETUP"
        grep -q prob_cli "$TESTS" && echo ":- use_module(probsrc(prob_cli), [])." >>"$SETUP"    # takes some time
    fi
    cat >"$TMP/bbedit_tests.pl" <<'PROLOG'
:- module(bbedit_tests, []).
:- use_module(library(plunit), []).
run :-
    prolog_flag(argv, [Main|Units]),
    on_exception(E, load_files(user:Main), print_message(error, E)),
    ( predicate_property(prob_startup:startup_prob, _) -> prob_startup:startup_prob ; true ),
    format(user_error, '~n@@loaded~n', []),
    on_exception(E2, plunit:run_tests(Units, [passed(P),failed(F),skipped(S)]), (print_message(error, E2), fail)),
    format(user_error, '~n@@tests ~w ~w ~w~n', [P,F,S]).
PROLOG
    # only the units of this file, not those of the files it uses
    UNITS=()
    while IFS= read -r unit; do UNITS+=("$unit"); done < <(perl -0777 -ne '
        s{/\*.*?\*/}{}gs; my %seen;
        while (/^\s*:-\s*begin_tests\(\s*(\x27[^\x27\n]+\x27|\w+)/gm) { (my $u = $1) =~ s/\x27//g; print "$u\n" unless $seen{$u}++ }' "$TESTS")
    OUTPUT=$(limited "$SICSTUS" --noinfo --nologo ${PATHS:+-l "$PATHS"} ${SETUP:+-l "$SETUP"} -l "$TMP/bbedit_tests.pl" \
        --goal "(bbedit_tests:run;true),halt." -a "$MAIN" "${UNITS[@]}" 2>&1)
    STATUS=$?
    # A test that fails gives a block of lines: ! FILE:LINE: followed by the reason. Other messages are only shown if they
    # are printed while loading the file, as tests can print messages, too.
    RESULTS=$(printf '%s\n' "$OUTPUT" | DOC="$TESTS" perl -ne '
        BEGIN { open(my $h, "<", $ENV{DOC}); while (<$h>) { $unit{$1} = $. if /^\s*:-\s*begin_tests\(\s*\x27?([^\x27,()\s]+)/ } }
        sub show { my $m = join " ", @msg; $m =~ s/\s+/ /g; $m =~ s/^ //; $m = substr($m, 0, 500) . "..." if length $m > 500;
            print(($at || "$ENV{DOC}:1"), ":1: error: $m\n") if @msg; @msg = (); undef $at }
        s/\e\[[0-9;]*m//g;
        if (/^\@\@/) { show(); $loaded = 1 if /^\@\@loaded/ }
        elsif (/^! (\/.*:\d+):\s*$/) { show(); $at = $1 }
        elsif (/^! PL-Unit: unit ([^\s:]+)/) { my $u = $1; show(); $at = "$ENV{DOC}:" . ($unit{$u} || 1); push @msg, /^! (.*)/ }
        elsif (/^! Approximate lines: (\d+)-\d+, file: \x27(.*)\x27/) { $at ||= "$2:$1" if @msg; show() }
        elsif (/^! ?(.*?)\s*$/) { push @msg, $1 if $1 ne "" && ($at || !$loaded) }
        else { show() }
        END { show() }')
    SUMMARY=$(printf '%s\n' "$OUTPUT" | perl -ne 'print "$1 passed, $2 failed" . ($3 ? ", $3 skipped" : "") if /^\@\@tests (\d+) (\d+) (\d+)/')
    if [ -z "$SUMMARY" ]; then
        if [ $STATUS -eq 142 ]; then REASON="the tests took more than $TIMEOUT seconds"
        else REASON="SICStus stopped before all tests were run (exit code $STATUS)"; fi
        RESULTS="$TESTS:1:1: error: $REASON${RESULTS:+
$RESULTS}"
    fi
    if [ -n "$1" ]; then
        [ -z "$RESULTS" ] || printf '%s\n' "$RESULTS"
        [ -z "$SUMMARY" ] || echo "${TESTS##*/}: $SUMMARY" >&2
        [ -z "$RESULTS" ]; exit
    elif [ -n "$RESULTS" ]; then
        show_results "${SUMMARY:+$TESTS:1:1: note: $SUMMARY
}$RESULTS"
    else
        show_message "${TESTS##*/}: $SUMMARY"
    fi
    exit 0
fi

# spxref finds calls of undefined predicates without loading the file, but also reports some that are fine.
# The Prolog program below therefore only shows those which it can confirm after loading.
[ -x "$SPXREF" ] && limited "$SPXREF" -c ${SPXREF_INIT[@]+"${SPXREF_INIT[@]}"} -w "$TMP/xref" "$MAIN" >/dev/null 2>&1
DOC="$FILE" perl -ne '
    print "undefined($1,$2,$3).\n" if index($_, "$ENV{DOC}:") == 0
        && / referenced undefined ([a-z]\w*|\x27[^\x27]+\x27):([a-z]\w*|\x27[^\x27]+\x27)\/(\d+)\s*$/' \
    "$TMP/xref" 2>/dev/null | sort -u >"$TMP/undefined.pl"
printf 'end.\n' >>"$TMP/undefined.pl"

cat >"$TMP/bbedit_check.pl" <<'PROLOG'
:- module(bbedit_check, []).
:- dynamic undefined/3, promised/2.
check :-
    prolog_flag(argv, [Main,File,Undefined]),
    on_exception(E, load_files(user:Main), print_message(error, E)),
    open(Undefined, read, U),
    repeat, read(U, T), ( T == end -> true ; assertz(T), fail ), !,
    close(U),
    open(Main, read, S),
    ( next_term(S, First, _), First = (:- D), module_decl(D, Module, Exports0) -> true ; Module = user, Exports0 = [] ),
    close(S),
    ( Main == File -> Exports = Exports0 ; Exports = [] ),
    clauses(File, promises),
    ( element(Name/Arity, Exports), missing(Module, Name, Arity),
      format('~n@@1 exported predicate ~w/~w is not defined~n', [Name,Arity]), fail ; true ),
    clauses(File, calls(Module)),
    format('~n@@loaded~n', []).

module_decl(module(M,L), M, L).
module_decl(module(M,L,_), M, L).

missing(Module, Name, Arity) :-
    functor(Goal, Name, Arity), \+ predicate_property(Module:Goal, _), \+ promised(Name, Arity).

% all terms that can be read; syntax errors have been reported by load_files
clauses(File, What) :-
    open(File, read, S),
    repeat,
      next_term(S, T, L),
      ( T == end_of_file -> true ; process(What, T, L), fail ), !,
    close(S).
next_term(S, T, L) :-
    repeat, on_exception(_, read_term(S, T0, [layout(L0),syntax_errors(quiet)]), fail), !, T = T0, L = L0.

% predicates which are imported explicitly or defined in C may only become available at runtime
process(promises, T, _) :- inside(T, use_module(_,L)), element(N/A, L), assertz(promised(N,A)).
process(promises, (:- attribute(_)), _) :- assertz(promised(get_atts,2)), assertz(promised(put_atts,2)).
process(promises, foreign(_,G), _) :- callable(G), functor(G, N, A), assertz(promised(N,A)).
process(promises, foreign(_,_,G), _) :- callable(G), functor(G, N, A), assertz(promised(N,A)).
process(calls(M), T, L) :-
    \+ inside(T, use_module(_)), % loads other predicates at runtime
    ( T = (_ :- B) -> L = [_,_,LB], call_in(B, LB, 0, M, G) ; T = (_ --> B), L = [_,_,LB], dcg_call(B, LB, M, G) ),
    G = call(M2,N,A,Line),
    undefined(M2, N, A), missing(M2, N, A),
    \+ \+ ( M2 == M ; predicate_property(M2:P, dynamic) ; predicate_property(M2:P, compiled) ), % M2 has been loaded
    format('~n@@~w ~w/~w is not defined in module ~w~n', [Line,N,A,M2]).

% call_in(Goal, Layout, NrOfAdditionalArguments, Module, -Call)
call_in(G, _, _, _, _) :- var(G), !, fail.
call_in(M:G, [_,_,L], K, _, C) :- !, atom(M), call_in(G, L, K, M, C).
call_in(G, L, K, M, C) :-
    callable(G), G =.. [N|Args], length(Args, A0), A is A0+K,
    ( L = [Line|Ls] -> true ; Line = L, Ls = [] ),
    ( integer(Line), C = call(M,N,A,Line)
    ; functor(G2, N, A), meta_spec(G2, M, Spec), nth_arg(1, Args, Ls, I, Arg, LArg), arg(I, Spec, S),
      ( integer(S) -> call_in(Arg, LArg, S, M, C)
      ; S == (//) -> dcg_call(Arg, LArg, M, C)
      ; S == (^) -> strip(Arg, LArg, Arg2, L2), call_in(Arg2, L2, 0, M, C) ) ).
meta_spec((_,_), _, S) :- !, S = (0,0).
meta_spec((_;_), _, S) :- !, S = (0;0).
meta_spec((_->_), _, S) :- !, S = (0->0).
meta_spec(\+(_), _, S) :- !, S = \+(0).
meta_spec(G, M, S) :- predicate_property(M:G, meta_predicate(S)), !.
strip(X, L, X, L) :- var(X), !.
strip(_^X, [_,_,L], Y, L2) :- !, strip(X, L, Y, L2).
strip(X, L, X, L).

dcg_call(B, _, _, _) :- var(B), !, fail.
dcg_call((X,Y), [_,LX,LY], M, C) :- !, ( dcg_call(X, LX, M, C) ; dcg_call(Y, LY, M, C) ).
dcg_call((X;Y), [_,LX,LY], M, C) :- !, ( dcg_call(X, LX, M, C) ; dcg_call(Y, LY, M, C) ).
dcg_call((X->Y), [_,LX,LY], M, C) :- !, ( dcg_call(X, LX, M, C) ; dcg_call(Y, LY, M, C) ).
dcg_call(\+(X), [_,LX], M, C) :- !, dcg_call(X, LX, M, C).
dcg_call({G}, [_,L], M, C) :- !, call_in(G, L, 0, M, C).
dcg_call(!, _, _, _) :- !, fail.
dcg_call([], _, _, _) :- !, fail.
dcg_call([_|_], _, _, _) :- !, fail.
dcg_call(B, L, M, C) :- call_in(B, L, 2, M, C).

nth_arg(I, [X|_], [L|_], I, X, L).
nth_arg(I0, [_|Xs], [_|Ls], I, X, L) :- I1 is I0+1, nth_arg(I1, Xs, Ls, I, X, L).
inside(T, _) :- var(T), !, fail.
inside(T, T).
inside(T, X) :- compound(T), T =.. [_|Args], element(A, Args), inside(A, X).
element(X, L) :- nonvar(L), L = [Y|Ys], ( X = Y, nonvar(Y) ; element(X, Ys) ).
PROLOG

OUTPUT=$(limited "$SICSTUS" --noinfo --nologo ${PATHS:+-l "$PATHS"} -l "$TMP/bbedit_check.pl" --goal "bbedit_check:check,halt." -a "$MAIN" "$FILE" "$TMP/undefined.pl" 2>&1)
STATUS=$?

# SICStus prints blocks of lines starting with "! " (errors) or "* " (warnings), which end with
#   ! Approximate lines: 12-14, file: '/path/file.pl'
# The first number is the line after the previous clause, so blank lines and comments are skipped.
# Only problems of the document and errors in other files are shown; warnings in other files are counted.
RESULTS=$(printf '%s\n' "$OUTPUT" | DOC="$FILE" perl -ne '
    use strict; our (@msg, $kind, $exact, $here, %text, $others);
    sub first_line { my ($f, $a, $b) = @_;
        if (!$text{$f}) { open(my $h, "<", $f) or return $a; $text{$f} = [<$h>] }
        my $comment = 0;
        for my $i ($a .. $b) { $_ = $text{$f}[$i-1] // ""; my $l = $_;
            if ($comment) { next unless $l =~ s/^.*?\*\///; $comment = 0 }
            $l =~ s/\/\*.*?\*\///g; if ($l =~ s/\/\*.*//s) { $comment = 1 }
            return $i if $l =~ /^\s*[^\s%]/ }
        return $a }
    sub show { my ($f, $l, $k, $m) = @_; print "$f:$l:1: $k: $m\n" }
    my $doc = $ENV{DOC}; s/\e\[[0-9;]*m//g;
    if (/^\@\@(\d+) (.*)/) { show($doc, $1, "warning", $2) }
    elsif (/^([!*]) Approximate lines: (\d+)-(\d+), file: \x27(.*)\x27/) {
        my ($a, $b, $f) = ($2, $3, $4); my $k = $1 eq "!" ? "error" : "warning";
        $f =~ s/\\([\x27\\])/$1/g;
        if ($f eq $doc || $k eq "error") { show($f, $exact || first_line($f, $a, $b), $k, join(" ", @msg)) }
        else { $others++ }
        @msg = (); $exact = 0 }
    elsif (/^! in line (\d+)/) { $exact = $1 }
    elsif (/^([!*]) ?(.*?)\s*$/) { push @msg, $2 if $2 ne "" }
    elsif (@msg) { show($doc, $exact || 1, "error", join(" ", @msg)); @msg = (); $exact = 0 }
    END { show($doc, $exact || 1, "error", join(" ", @msg)) if @msg; print STDERR $others if $others }' 2>"$TMP/others" | sort -u -t: -k1,1 -k2,2n -k4)
OTHERS=$(cat "$TMP/others")

# never report success if SICStus did not finish
if ! printf '%s\n' "$OUTPUT" | grep -q '^@@loaded$'; then
    if [ $STATUS -eq 142 ]; then REASON="loading took more than $TIMEOUT seconds"
    else REASON="SICStus stopped before the file was completely checked (exit code $STATUS)"; fi
    RESULTS="$FILE:1:1: error: $REASON${RESULTS:+
$RESULTS}"
fi

if [ -n "$1" ]; then
    [ -z "$RESULTS" ] || printf '%s\n' "$RESULTS"
elif [ -n "$RESULTS" ]; then
    show_results "$RESULTS"
else
    show_message "No problems found in ${FILE##*/}${OTHERS:+ ($OTHERS warnings in other files)}"
fi
