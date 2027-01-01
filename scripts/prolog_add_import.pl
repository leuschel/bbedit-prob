#!/usr/bin/perl
# Import the predicate at the insertion point of the front BBEdit document: add it to the use_module directive of its module
# or write a new directive. If several modules export the predicate, BBEdit asks which one to use.
#
# Outside of BBEdit: prolog_add_import.pl FILE.pl NAME/ARITY [MODULE-FILE-OR-LIBRARY] prints the changed file;
# if there are several modules, they are listed instead.
use strict;
use warnings;
use Cwd ();
use File::Basename ();

# The functions of the language server; in the BBEdit package it is in another folder
my $folder = File::Basename::dirname(Cwd::abs_path($0));
my ($server) = grep { -f } "$folder/prolog-indenter", "$folder/../../Language Servers/prolog-indenter";
if (!defined $server) { message('prolog-indenter was not found: run make install again.') }
require $server;

sub applescript {
    my ($script, @arguments) = @_;
    open my $out, '-|:encoding(UTF-8)', 'osascript', '-e', $script, @arguments or return;
    my $result = do { local $/; <$out> };
    close $out or return;
    chomp $result;
    return $result;
}

sub message {
    my ($text) = @_;
    if (defined $ENV{BB_DOC_NAME}) {
        my $bytes = $text;
        utf8::encode($bytes) if utf8::is_utf8($bytes);
        applescript('on run argv
            tell application "BBEdit" to display alert "Add Import" message (item 1 of argv)
        end run', $bytes);
    }
    print STDERR "$text\n";
    exit 1;
}

# How a module of the project is written in a directive of a file, e.g., probsrc(tools): as in the other files of the same
# folder or else of the project; a relative path is only taken from files of the same folder.
sub specification {
    my ($file, $path) = @_;
    (my $folder = $file) =~ s{/[^/]*$}{};
    my ($base) = $path =~ m{([^/]+?)\.\w+$};
    my %count;
    for my $other (@{ (main::project_files($file) || { files => [] })->{files} }) {
        my $text = main::read_bytes($other);
        next if !defined $text || $text !~ /^\s*:-\s*(?:use_module|load_files)\s*\([^,\n]*\b\Q$base\E\b/m;
        my $masked = main::mask($text);
        (my $other_folder = $other) =~ s{/[^/]*$}{};
        for my $d (main::import_directives(\$masked)) {
            next if $d->{spec} !~ /(?<!\w)\Q$base\E(?!\w)/ || $d->{kind} eq 'include';
            my $relative = $d->{spec} !~ /^[a-z]\w*\(/;
            next if $relative && $other_folder ne $folder;
            next if !grep { $_ eq $path } main::resolve($other, $d->{spec});
            $count{ $d->{spec} } += $other eq $file ? 10_000 : $other_folder eq $folder ? 100 : 1;
        }
    }
    my ($best) = sort { $count{$b} <=> $count{$a} || $a cmp $b } keys %count;
    return $best if defined $best;
    # nobody uses this module yet: a path relative to the folder of the file
    my @from = split m{/}, $folder;
    my @to = split m{/}, $path;
    while (@from && @to && $from[0] eq $to[0]) { shift @from; shift @to }
    my $relative = join '/', ('..') x @from, @to;
    $relative =~ s/\.pl$//;
    return $relative =~ /^[a-z]\w*$/ ? $relative : "'$relative'";
}

# The change of a text in bytes that imports a predicate: (start, end, replacement) or a message as the only result
sub change {
    my ($text, $file, $id, $provider) = @_;
    my ($name, $arity) = $id =~ m{^(.*)/(\d+)$}s;
    my $item = ($name =~ /^[a-z]\w*$/ ? $name : "'$name'") . "/$arity";
    my $masked = main::mask($text);
    my @imports = main::import_directives(\$masked);

    # code that depends on a condition is not changed
    my ($depth, $from, @conditional) = (0);
    while ($masked =~ /^\s*:-\s*(?:(if)\s*\(|(endif)\b)/gm) {
        if (defined $1) { $from = $-[0] if !$depth++ }
        elsif ($depth && !--$depth) { push @conditional, [$from, $+[0]] }
    }
    my $plain = sub { my ($p) = @_; return !grep { $_->[0] <= $p && $p < $_->[1] } @conditional };

    my @same = grep { my $d = $_; $d->{kind} ne 'include' && grep { $_ eq $provider->{path} } main::resolve($file, $d->{spec}) } @imports;
    for (@same) {
        return "$id is already imported from $_->{spec}." if !$_->{items} && !$_->{unknown} && $_->{kind} ne 'load_files';
        return "$id is already imported from $_->{spec}." if grep { "$_->[0]/$_->[1]" eq $id } @{ $_->{items} || [] };
    }
    my ($d) = grep { $_->{kind} eq 'use_module' && $_->{items} && defined $_->{close} && $plain->($_->{start}) } @same;
    if ($d) {
        my $end = $d->{item_end};
        return ($end, $end, $item) if !@{ $d->{items} };
        my $start = rindex($text, "\n", $end - 1) + 1;
        my ($last) = grep { $_->[3] == $end } @{ $d->{items} };
        my $prefix = $last ? substr($text, $start, $last->[2] - $start) : 'op(';
        return ($end, $end, "\n$prefix$item") if $prefix =~ /^\s*,\s*$/;        # the comma is at the beginning of the line
        return ($end, $end, ",\n$prefix$item") if $prefix =~ /^\s*$/;
        my $list = substr $masked, $d->{open}, $end - $d->{open};
        my $space = $list =~ /,( *)\S[^,]*$/ ? $1 : ' ';
        return ($end, $end, ",$space$item") if $end - $start + length($item) < 118;
        my $first = $d->{items}[0][2];
        return ($end, $end, ",\n" . ' ' x ($first - (rindex($text, "\n", $first) + 1)) . $item);
    }

    my $spec = $provider->{spec} || specification($file, $provider->{path});
    my $directive = ":- use_module($spec, [$item]).";
    # after the last import before the first clause, or else after the module directive
    my $position;
    my $first_clause = $masked =~ /^(?:[a-z][\w\x80-\xff]*|'[^'\n]*')\s*(?:\(|:-|-->|\.)/m ? $-[0] : length $masked;
    for (@imports) { $position = $_->{end} if $_->{kind} =~ /^(?:use_module|load_files|ensure_loaded)$/ && $_->{end} <= $first_clause && $plain->($_->{start}) }
    my $blank = '';
    if (!defined $position && $masked =~ /^\s*:-\s*module\s*\((?:'[^'\n]*'|[^.']|\.(?!\s|\z))*\)\s*\./m) { $position = $+[0]; $blank = "\n" }
    return (0, 0, "$directive\n") if !defined $position;
    my $line_end = index $text, "\n", $position;    # after a comment in the same line
    return ($position, $position, "\n$blank$directive") if $line_end < 0;
    $line_end = index($masked, "\n", $line_end) if $line_end >= 0;
    # a block comment that starts here ends in another line
    my $comment = rindex(substr($text, $position, $line_end - $position), '/*');
    if ($comment >= 0 && index(substr($text, $position + $comment, $line_end - $position - $comment), '*/') < 0) { $line_end = $position }
    return ($line_end, $line_end, "\n$blank$directive");
}

# The providers of a predicate that can be imported in a file
sub candidates {
    my ($file, $id) = @_;
    (my $folder = $file) =~ s{/[^/]*$}{};
    my @found = main::providers($file, $id);
    # modules of the project that are in the same folder or are used by this file first
    my $text = main::read_bytes($file);
    my $masked = main::mask(defined $text ? $text : '');
    my %used = map { $_ => 1 } map { main::resolve($file, $_->{spec}) } main::import_directives(\$masked);
    return sort { ($used{ $b->{path} } || 0) <=> ($used{ $a->{path} } || 0) || ($a->{project} || 0) <=> ($b->{project} || 0)
                  || (index($b->{path}, "$folder/") == 0) <=> (index($a->{path}, "$folder/") == 0) || $a->{path} cmp $b->{path} } @found;
}

sub label {
    my ($file, $provider) = @_;
    return $provider->{spec} if $provider->{spec};
    my $root = main::project($file);
    my $path = $provider->{path};
    $path =~ s{^\Q$root\E/}{} if defined $root;
    return $path;
}

if (defined $ENV{BB_DOC_NAME} && !@ARGV) {
    my $file = $ENV{BB_DOC_PATH};
    message('Please save the document first.') if !defined $file || $file eq '';
    message('This script is for Prolog programs (.pl, .pro, .plt).') if $file !~ /\.(?:pl|pro|plt)$/;
    my $input = applescript('tell application "BBEdit"
        set d to text document 1
        set s to selection of text of d
        return ((ID of d) as text) & linefeed & (characterOffset of s) & linefeed & (contents of text of d)
    end tell');
    my ($document, $offset, $text) = defined $input ? $input =~ /^(\d+)\n(\d+)\n(.*)$/s : ();
    message('Could not read the document.') if !defined $text;
    $text =~ s/\r\n?/\n/g;

    # BBEdit counts UTF-16 units from 1
    my $position = 0;
    my $units = $offset - 1;
    if ($text =~ /[\x{10000}-\x{10ffff}]/) {
        while ($units > 0 && $position < length $text) { $units -= ord(substr $text, $position, 1) > 0xFFFF ? 2 : 1; $position++ }
    }
    else { $position = $units }
    my $before = substr $text, 0, $position;
    my $line = $before =~ tr/\n//;
    my $lines = main::lines($text);
    my ($name, $start, $end, $arity) = main::predicate_at($lines, $line, $position - (rindex($before, "\n") + 1));
    message('There is no predicate at the insertion point.') if !defined $name;

    # grammar rules and the arguments of maplist etc. are called with additional arguments
    my $bytes = $text;
    utf8::encode($bytes);
    my %meta;
    main::meta_predicates(\$bytes, \%meta);
    $meta{"\0$_"} = 1 for map { m{^(.*)/\d+$}s ? $1 : () } keys %meta;
    my $prefix = join "\n", @$lines[0 .. $line - 1], substr $lines->[$line], 0, $start;
    my $key = $name;
    utf8::encode($_) for $prefix, $key;
    my ($here) = grep { $_->[0] == length $prefix } main::occurrences(\$bytes, $key, \%meta);
    $arity = $here->[3] if $here;
    message("The number of arguments of $name is not clear.") if !defined $arity;
    my $id = "$key/$arity";

    message("$name/$arity is a built-in predicate: no import is needed.") if main::built_in($id);
    my @found = candidates($file, $id);
    message("No module of this project or of the SICStus library exports $name/$arity.") if !@found;
    my $provider = $found[0];
    if (@found > 1) {
        my @labels = map { label($file, $_) } @found;
        my $choice = applescript('on run argv
            tell application "BBEdit"
                activate
                set c to choose from list (rest of argv) with title "Add Import" with prompt (item 1 of argv) default items {item 2 of argv}
            end tell
            if c is false then return ""
            return item 1 of c
        end run', "Import $name/$arity from:", @labels);
        exit 0 if !defined $choice || $choice eq '';
        utf8::encode($choice);
        ($provider) = map { $found[$_] } grep { $labels[$_] eq $choice } 0 .. $#found;
        message("Could not find $choice.") if !$provider;
    }
    my ($from, $to, $new) = change($bytes, $file, $id, $provider);
    message($from) if !defined $new;

    # The character before the new text is replaced by this character and the new text, or the one after it
    my $part = substr $bytes, 0, $from;
    utf8::decode($part);
    my $at = length($part) + ($part =~ tr/\x{10000}-\x{10ffff}//);    # the number of units before the new text
    my $done = applescript('on run argv
        set n to (item 2 of argv) as integer
        set t to item 3 of argv
        tell application "BBEdit"
            set d to text document id ((item 1 of argv) as integer)
            set s to selection of text of d
            set a to characterOffset of s
            set b to length of s
            if n > 0 then
                set contents of (characters n thru n of text of d) to ((contents of (characters n thru n of text of d)) as text) & t
            else
                set contents of (characters 1 thru 1 of text of d) to t & ((contents of (characters 1 thru 1 of text of d)) as text)
            end if
            if a > n then set a to a + (length of t)
            if b > 0 then
                select (characters a thru (a + b - 1) of text of d)
            else
                select (insertion point before character a of text of d)
            end if
        end tell
        return "ok"
    end run', $document, $at, $new);
    message('Could not change the document.') if !defined $done;
    my $shown = label($file, $provider);
    applescript('on run argv
        tell application "BBEdit" to display dialog (item 1 of argv) with title "Add Import" buttons {"OK"} default button 1 giving up after 2
    end run', "$id is now imported from $shown");
    exit 0;
}

my ($file, $id, $wanted) = @ARGV;
die "Usage: prolog_add_import.pl FILE.pl NAME/ARITY [MODULE]\n" if !defined $id || $id !~ m{^.+/\d+$};
$file = Cwd::abs_path($file);
my $text = defined $file ? main::read_bytes($file) : undef;
die "Cannot open $ARGV[0]\n" if !defined $text;
die "$id is a built-in predicate\n" if main::built_in($id);
my @found = candidates($file, $id);
@found = grep { label($file, $_) eq $wanted } @found if defined $wanted;
die "No module exports $id\n" if !@found;
if (@found > 1) { print STDERR map { label($file, $_) . "\n" } @found; exit 2 }
my ($from, $to, $new) = change($text, $file, $id, $found[0]);
if (!defined $new) { print STDERR "$from\n"; exit 1 }
substr($text, $from, $to - $from) = $new;
print $text;
