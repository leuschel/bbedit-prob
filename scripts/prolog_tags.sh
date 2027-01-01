#!/bin/bash
# Write a tags file with the predicates of all Prolog files of a project. BBEdit uses it for Search > Find Definition,
# for the Definitions submenu of the contextual menu and for completion. Run the script again after larger changes.
#
# In BBEdit the project is the git repository containing the front document, or the folder of the document.
# Outside of BBEdit: prolog_tags.sh FOLDER

message() {
    if [ -n "$BB_DOC_NAME" ]; then
        osascript - "$1" >/dev/null 2>&1 <<'OSA'
on run argv
    tell application "BBEdit" to display dialog (item 1 of argv) with title "Prolog tags" buttons {"OK"} default button 1 giving up after 5
end run
OSA
    fi
    echo "$1" >&2
}

if [ -n "$1" ]; then
    ROOT="$1"
else
    [ -n "$BB_DOC_PATH" ] || { message "Please save the document first: the tags are created for its project."; exit 1; }
    case "$BB_DOC_PATH" in
        *.pl|*.pro|*.plt) ;;
        *) message "This script is for Prolog programs (.pl, .pro, .plt)."; exit 1 ;;
    esac
    ROOT="$(dirname "$BB_DOC_PATH")"
    ROOT="$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null || echo "$ROOT")"
fi
cd "$ROOT" || { message "Could not open the folder $ROOT"; exit 1; }

# do not overwrite the tags of other tools
if [ -e tags ] && ! head -5 tags | grep -q 'prolog_tags.sh'; then
    message "$ROOT/tags was not created by this script and has not been changed."
    exit 1
fi

# in a git repository only files which are not ignored
list() {
    if git rev-parse --git-dir >/dev/null 2>&1; then
        git ls-files -z --cached --others --exclude-standard -- '*.pl' '*.pro' '*.plt'
    else
        find . -name '.?*' -prune -o -type f \( -name '*.pl' -o -name '*.pro' -o -name '*.plt' \) -print0
    fi
}

TMP=$(mktemp "$PWD/.tags.XXXXXX") || { message "Could not write to $ROOT"; exit 1; }
trap 'rm -f "$TMP"' EXIT
RESULT=$(list | TAGS="$TMP" perl -0 -ne '
    use strict; use warnings;
    our (%tags, $files);
    our $comment = qr{/\*.*?(?:\*/|\z)|%[^\n]*}s;
    our $string  = qr{(?<!\w)0\x27(?:\\(?:x[0-9A-Fa-f]+\\|[0-7]+\\|.)|\x27\x27|.)|"(?:[^"\\]|\\(?:x[0-9A-Fa-f]+\\|[0-7]+\\|.))*+"|\x27(?:[^\x27\\]|\\(?:x[0-9A-Fa-f]+\\|[0-7]+\\|.))*+\x27}s;
    our $end     = qr{\.(?=\s|%|\z)};
    our $rest    = qr{(?>[^.%/\x27"0]++|$comment|$string|\.(?!\s|%|\z)|(?<=[-+*\\^<>=~:?\@#&\$.])\.|[/0\x27"])*+$end}s;
    our $name    = qr{[a-z]\w*+|\x27(?:[^\x27\\\n]|\x27\x27|\\(?:x[0-9A-Fa-f]+\\|[0-7]+\\|.))++\x27};
    our $args    = qr{(\((?:[^()%/\x27"0]++|$comment|$string|(?-1)|[/0\x27"])*+\))}s;

    sub arity { # number of arguments of a list in parentheses
        my $s = substr($_[0], 1, -1); my ($depth, $n) = (0, 1);
        while ($s =~ /\G(?:($comment|$string)|(.))/gs) {
            next if defined $1;
            if ($2 =~ /[(\[{]/) { $depth++ } elsif ($2 =~ /[)\]}]/) { $depth-- } elsif ($2 eq "," && !$depth) { $n++ } }
        return $n }
    sub add { my ($file, $text, $module, $pos, $name, $arity, $signature, $kind) = @_;
        $name =~ s/^\x27(.*)\x27$/$1/s;
        return if $name =~ /[\t\n]/ || $tags{"$name\0$file\0$arity"};
        my $start = rindex($text, "\n", $pos - 1) + 1; $start = 0 if $pos == 0;
        my $stop = index($text, "\n", $pos); $stop = length $text if $stop < 0;
        my $line = substr($text, $start, $stop - $start); $line =~ s/\r$//; $line =~ s/([\\\/])/\\$1/g;
        $signature =~ s/\s+/ /g; $signature = substr($signature, 0, 80) . "...)" if length $signature > 84;
        $tags{"$name\0$file\0$arity"} = "$name\t$file\t/^$line\$/;\"\t$kind\tmodule:$module\tsignature:$signature\n" }

    chomp; my $file = $_; $file =~ s/^\.\///;
    open(my $h, "<", $file) or next; my $text = do { local $/; <$h> }; close $h; $files++;
    my ($module, %declared) = ("user"); pos($text) = 0;
    while (pos($text) < length $text) {
        if ($text =~ /\G(?:\s++|$comment)/gc) { next }
        my $pos = pos $text;
        if ($text =~ /\G:-($rest)/gc) {
            my ($directive, $offset) = ($1, $pos + 2);
            if ($directive =~ /^\s*module\(\s*($name)/) { ($module = $1) =~ s/\x27//g }
            elsif ($directive =~ /^\s*(?:dynamic|multifile|discontiguous)\b/) {
                while ($directive =~ /($name)\s*\/\s*(\d+)/g) { $declared{"$1/$2"} //= [$offset + $-[1], $1, $2] } }
        } elsif ($text =~ /\G(?:($name):)?($name)(?=\(|\s*+(?::-|-->)|$end)/gc) {
            my $n = $2; my $signature = $text =~ /\G$args/gc ? $1 : "";
            my $arity = $signature eq "" ? 0 : arity($signature);
            if ($text =~ /\G\s*+(?::-|-->|$end)/gc) {   # otherwise the head is an operator like p(X) <:> Y
                my $grammar = substr($text, $-[0], $+[0] - $-[0]) =~ /-->/;
                my $fact = substr($text, $+[0] - 1, 1) eq ".";
                add($file, $text, $module, $pos, $n, $arity . ($grammar ? "//" : ""), $signature || "()", $grammar ? "g" : "p");
                next if $fact }
            $text =~ /\G$rest/gc or last;
        } else { $text =~ /\G$rest/gc or last }
    }
    for (sort keys %declared) { my ($pos, $n, $a) = @{$declared{$_}};
        add($file, $text, $module, $pos, $n, $a, $a ? "(" . join(",", ("_") x $a) . ")" : "()", "d") }
    END { open(my $o, ">", $ENV{TAGS}) or die "$!\n";
        print $o "!_TAG_FILE_FORMAT\t2\t/extended format/\n!_TAG_FILE_SORTED\t1\t/0=unsorted, 1=sorted/\n",
                 "!_TAG_PROGRAM_NAME\tprolog_tags.sh\t/bbedit-prob/\n", map { $tags{$_} } sort { $tags{$a} cmp $tags{$b} } keys %tags;
        close $o or die "$!\n"; printf "%d predicates in %d files", scalar(keys %tags), $files // 0 }
' ) 2>&1
STATUS=$?
if [ $STATUS -ne 0 ] || ! grep -qv '^!' "$TMP"; then
    message "No tags created for $ROOT: ${RESULT:-no predicates found}"
    exit 1
fi
chmod 644 "$TMP" && mv -f "$TMP" tags || { message "Could not write $ROOT/tags"; exit 1; }
message "$RESULT: $ROOT/tags"
