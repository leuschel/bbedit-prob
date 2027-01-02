#!/usr/bin/perl
# Find the predicates of a Prolog project that are never used and show them in a BBEdit results window.
# The files are only read, no Prolog system is needed. In BBEdit the project is the one of the front document.
#
# Outside of BBEdit: prolog_dead_code.pl [--all] FOLDER|FILE.pl prints them as file:line:column: kind: message;
# for a file only the predicates of this file are shown, but the whole project is searched.
#   warning: nothing in the project uses the predicate
#   note:    it is exported but not used by the project, or only used by tests
# With --all also predicates that are never called, but whose name occurs as data: they may be called with call/N.
use strict;
use warnings;
use Cwd ();
use File::Basename ();
use File::Temp ();
use Storable ();

# The functions of the language server; in the BBEdit package it is in another folder
my $folder = File::Basename::dirname(Cwd::abs_path($0));
my ($server) = grep { -f } "$folder/prolog-indenter", "$folder/../../Language Servers/prolog-indenter";
if (!defined $server) { message('prolog-indenter was not found: run make install again.'); exit 1 }
require $server;

sub applescript {
    my ($script, @arguments) = @_;
    open my $out, '-|', 'osascript', '-e', $script, @arguments or return;
    my $result = do { local $/; <$out> };
    close $out or return;
    return $result;
}

sub message {
    my ($text) = @_;
    applescript('on run argv
        tell application "BBEdit" to display dialog (item 1 of argv) with title "Find Dead Code" buttons {"OK"} default button 1 giving up after 10
    end run', $text) if defined $ENV{BB_DOC_NAME};
    print STDERR "$text\n";
}

my $ESCAPE  = qr{\\(?:x[0-9a-fA-F]+\\|[0-7]+\\|.)}s;
my $ATOM    = qr{'(?:[^'\\]|''|$ESCAPE)*+(?:'|\z)}s;
my $SKIP    = qr{%[^\n]*|/\*.*?(?:\*/|\z)|"(?:[^"\\]|$ESCAPE)*+(?:"|\z)|`(?:[^`\\]|$ESCAPE)*+(?:`|\z)}s;
my $NUMBER  = qr{0'(?:\\x[0-9a-fA-F]+\\|\\[0-7]+\\|\\.|''|[^\\])|\d+'[0-9a-zA-Z]+|\d+(?:\.\d+)?(?:[eE][-+]?\d+|Inf|Nan)?\w*}s;
my $W       = qr{[\w\x80-\xff]};
my $SYMBOL  = qr{[-+*/\\^<>=~:.?@\#&\$]};

# Directives whose arguments are no uses of the predicates they name
my $DECLARATION = qr/^(?:module|use_module|ensure_loaded|load_files|include|reexport|block|mode|meta_predicate|volatile|discontiguous
    |op|set_prolog_flag|module_info|enable_profiling|table|det|pred
    |end_tests|dynamic|multifile|chr_constraint|attribute)$/x;
# Directives that are tests or specifications of predicates
my $TEST = qr/^(?:assert_must_|(?:assert_from_template|assert_pre|assert_post|(?:def)?spec(?:_\w+)?)$)/;
# Predicates that are called by Prolog systems
my %HOOK = map { $_ => 1 } qw(portray/1 portray_message/2 message_hook/3 query_hook/6 query_class_hook/5 query_input_hook/3
    query_map_hook/4 generate_message_hook/3 generate_message/3 print_message_hook/3 message/3 messages/3 error_exception/1 term_expansion/2
    term_expansion/4 term_expansion/6 goal_expansion/2 goal_expansion/4 goal_expansion/5 file_search_path/2 library_directory/1 runtime_entry/1
    unknown_predicate_handler/3 breakpoint_expansion/2 debugger_command_hook/2 verify_attributes/3 attribute_goal/2
    attribute_goals/3 project_attributes/2 attr_unify_hook/2 attr_portray_hook/2 exception/3 prolog_load_file/2 foreign/2 foreign/3
    foreign_resource/2 dispatch_global/4 main/0 user_help/0 term_expansion_hook/2);

# What a file defines and uses. Uses are [from, type, name, arity, module, line]: from is Name/Arity or @test, @root;
# type is call, write (assert, retractall), data (a term with at most this number of arguments) or exact (Name/Arity).
# module is undef, a name or * if it is a variable.
sub analyse {
    my ($path, $meta) = @_;
    my $text = main::read_bytes($path);
    return if !defined $text;
    my $result = { path => $path, defined => {}, uses => [], roots => {}, multifile => {}, prefixes => [] };
    my $masked = main::mask($text);
    $result->{loads} = [map { { kind => $_->{kind}, spec => $_->{spec}, items => $_->{items} && [map { "$_->[0]/$_->[1]" } @{ $_->{items} }] } }
                        main::import_directives(\$masked)];
    my $chr = $masked =~ /^\s*:-\s*(?:chr_constraint|constraints)\b/m;
    push @{ $result->{prefixes} }, $1 while $masked =~ /\batom_concat\s*\(\s*'?([a-z]\w{2,})'?\s*,/g;
    while ($masked =~ /\batom_concat\s*\(\s*[A-Z_]\w*\s*,\s*('?)(\w{3,})'?\s*,/g) { push @{ $result->{suffixes} }, $2 if $1 || $2 !~ /^_?[A-Z]/ }
    my %goals = map { $_->[0] => $_ } grep { $_->[4] ne 'declaration' } main::occurrences(\$text, undef, $meta);

    my (%seen, @atoms, @stack);
    my ($begin, $line, $counted, $tests) = (undef, 1, 0, 0);
    my ($directive, $rule) = (0, 0);
    my $line_of = sub {
        my ($position) = @_;
        $line += substr($text, $counted, $position - $counted) =~ tr/\n//;
        $counted = $position;
        return $line;
    };
    my $use = sub {
        my ($from, $type, $name, $arity, $module, $position) = @_;
        return if $seen{ join "\0", $from, $type, $name, $arity, defined $module ? $module : '' }++;
        push @{ $result->{uses} }, [$from, $type, $name, $arity, $module, $line_of->($position)];
    };
    my $module_before = sub {    # the module in m:p or M:p
        my ($position) = @_;
        my $before = substr $text, $position > 80 ? $position - 80 : 0, $position > 80 ? 80 : $position;
        return if $before !~ /(?<!$SYMBOL):\s*\z/;
        return $1 if $before =~ /(?<!$W)'?([a-z]$W*)'?\s*:\s*\z/;
        return '*';
    };
    my $finish = sub {
        my ($end) = @_;
        my $first = $atoms[0];
        my $from = '@root';
        my $kind = '';
        if ($directive) {
            $kind = $first ? $first->{name} : '';
            if ($kind eq 'begin_tests') { $tests = 1 }
            elsif ($kind eq 'end_tests') { $tests = 0 }
            $from = '@test' if $kind =~ $TEST || $tests;
        }
        elsif (!($rule && $chr)) {
            my ($head) = grep { $goals{ $_->{position} } && $goals{ $_->{position} }[4] eq 'definition' } @atoms;
            if ($head) {
                my ($position, $length, $name, $arity, undef, $module) = @{ $goals{ $head->{position} } };
                $from = "$name/$arity";
                my $d = $result->{defined}{$from} ||= { line => $line_of->($begin), module => $module, lines => 0, test => $tests };
                delete $d->{dynamic} and $d->{line} = $line_of->($begin);
                $d->{clauses}++;
                $d->{lines} += 1 + (substr($text, $begin, $end - $begin) =~ tr/\n//);
                $head->{head} = 1;
                if (defined $module) { $result->{roots}{$from} = 1 if $module eq 'user'; $result->{foreign}{$from} = $module }
                if ($tests && $name eq 'test') { $from = '@test'; delete $result->{defined}{"$name/$arity"} }
            }
        }
        for my $a (@atoms) {
            next if $a->{head};
            my ($position, $name) = @$a{qw(position name)};
            if ($directive && ($kind eq 'dynamic' || $kind eq 'public' || $kind eq 'multifile')) {
                next if !defined $a->{exact};
                my $id = "$name/$a->{exact}";
                my $module = $module_before->($position);
                if ($kind eq 'public') { $result->{roots}{$id} = 1 }
                elsif ($kind eq 'multifile') { $result->{defined}{$id} ||= { line => $line_of->($position), dynamic => 1, lines => 0 } if !defined $module; $result->{roots}{$id} = 1 if defined $module && $module eq 'user' }
                elsif (!defined $module) { $result->{defined}{$id} ||= { line => $line_of->($position), dynamic => 1, lines => 1, test => $tests } }
                next;
            }
            next if $directive && $kind =~ $DECLARATION;
            my $g = $rule && $chr ? undef : $goals{$position};
            my $from = $directive && $a == $first ? '@root' : $from;    # the directive itself is no test
            my $module = $module_before->($position);
            if (defined $a->{exact}) { $use->($from, 'exact', $name, $a->{exact}, $module, $position) }
            elsif ($g) {
                my $inside = defined $g->[8] ? $g->[8] : '';
                $use->($from, $inside =~ /^(?:assert[az]?|retractall)$/ ? 'write' : 'call', $name, $g->[3], $module, $position);
            }
            else { $use->($from, 'data', $name, $a->{arity}, $module, $position) }
        }
        @atoms = @stack = ();
        undef $begin;
        ($directive, $rule) = (0, 0);
    };
    pos($text) = $text =~ /\A#![^\n]*/ ? $+[0] : 0;
    my $length = length $text;
    while (pos($text) < $length) {
        next if $text =~ /\G(?:\s+|$SKIP)/gc;
        my $position = pos $text;
        my $new = !defined $begin;
        $begin = $position if $new;
        if ($text =~ /\G(?:($ATOM)|([a-z]$W*))/gc) {
            my $a = { position => $position, name => defined $2 ? $2 : substr($1, 1, -1), arity => 0 };
            my $end = pos $text;
            last if $new && $a->{name} eq 'end_of_file' && $text =~ /\G\s*\./gc;
            push @atoms, $a;
            if (substr($text, $end, 1) eq '(') { pos($text) = $end + 1; $a->{arity} = 1; push @stack, $a }
            elsif ($text =~ /\G\s*(\/\/?)\s*(\d+)(?!\w)/gc) { $a->{exact} = $2 + ($1 eq '//' ? 2 : 0) }
        }
        elsif ($text =~ /\G[(\[{]/gc) { push @stack, undef }
        elsif ($text =~ /\G[)\]}]/gc) { pop @stack }
        elsif ($text =~ /\G,/gc) { $stack[-1]{arity}++ if @stack && $stack[-1] }
        elsif ($text =~ /\G(?:$NUMBER|$W+)/gc) { }
        elsif ($text =~ /\G($SYMBOL+)/gc) {
            my $op = $1;
            if ($op eq '.' && $text =~ /\G(?=[\s%]|\z)/) { $finish->(pos $text) }
            elsif ($new && ($op eq ':-' || $op eq '?-')) { $directive = 1 }
            elsif ($op eq '<=>' || $op eq '==>') { $rule = 1 }
        }
        else { $text =~ /\G./gcs }
    }
    return $result;
}

# Apply a function to the files, with several processes
sub parallel {
    my ($files, $function) = @_;
    my $jobs = @$files < 20 ? 1 : 4;
    return map { $function->($_) } @$files if $jobs == 1;
    my $folder = File::Temp->newdir;
    my @order = sort { (-s $b || 0) <=> (-s $a || 0) } @$files;
    my @children;
    for my $j (0 .. $jobs - 1) {
        my $child = fork;
        die "Could not start a process: $!\n" if !defined $child;
        if (!$child) {
            my $ok = eval {
                Storable::store([map { $function->($order[$_]) } grep { $_ % $jobs == $j } 0 .. $#order], "$folder/$j");
                1;
            };
            print STDERR $@ if !$ok;
            require POSIX;
            POSIX::_exit($ok ? 0 : 1);
        }
        push @children, $child;
    }
    my $failed = 0;
    for (@children) { waitpid $_, 0; $failed = 1 if $? }
    die "The files could not be analysed.\n" if $failed;
    return map { @{ Storable::retrieve("$folder/$_") } } 0 .. $jobs - 1;
}

# The unused predicates of a project: a list of { file, line, kind, message } and a summary
sub dead_code {
    my ($root, $all) = @_;
    my @files = main::prolog_files($root);
    return if !@files;
    my %meta;
    for (@files) { my $t = main::read_bytes($_); main::meta_predicates(\$t, \%meta) if defined $t && index($t, 'meta_predicate') >= 0 }
    $meta{"\0$_"} = 1 for map { m{^(.*)/\d+$}s ? $1 : () } keys %meta;
    my %file = map { $_->{path} => $_ } parallel(\@files, sub { analyse($_[0], \%meta) });
    @files = grep { $file{$_} } @files;

    # Names in other source files, e.g., in Tcl code that calls Prolog
    my %outside;
    for my $path (split /\0/, do {
        open my $in, '-|', '/bin/sh', '-c', 'git -C "$0" ls-files -z 2>/dev/null', $root or die; local $/; my $x = <$in>; defined $x ? $x : '' }) {
        next if $path !~ m{\.(?:tcl|tk|c|cc|cpp|h|java|kt|py|rb|sh|bat|groovy|gradle|yml|P)$|(?:^|/)[^/.]*Makefile[^/]*$};
        my $text = main::read_bytes("$root/$path");
        next if !defined $text || length $text > 5_000_000;
        $outside{$1} = 1 while $text =~ /(?<!\w)([a-z]\w*)/g;
    }

    # Included files belong to the files that include them: a unit is a file and what it includes
    my (%included, %unit, %by_module, %has_module);
    my %resolved;
    my $resolve = sub { my ($path, $spec) = @_; return @{ $resolved{"$path\0$spec"} ||= [grep { $file{$_} } main::resolve($path, $spec)] } };
    for my $path (@files) { $included{$_} = 1 for map { $resolve->($path, $_->{spec}) } grep { $_->{kind} eq 'include' } @{ $file{$path}{loads} } }
    for my $path (@files) {
        my $e = main::exports($path);
        next if $included{$path} && !defined $e->{module};
        my (%seen, @parts);
        my @todo = ($path);
        while (defined(my $part = shift @todo)) {
            next if $seen{$part}++;
            push @parts, $part;
            push @todo, map { $resolve->($part, $_->{spec}) } grep { $_->{kind} eq 'include' } @{ $file{$part}{loads} };
        }
        $unit{$path} = { parts => \@parts, exports => $e->{names} || {}, module => $e->{module} };
        push @{ $by_module{ $e->{module} } }, $path if defined $e->{module};
    }

    # The predicates: nodes are "unit\0Name/Arity"
    my (%node, %by_id, %by_name);
    for my $path (sort keys %unit) {
        my $u = $unit{$path};
        for my $part (@{ $u->{parts} }) {
            my $f = $file{$part};
            while (my ($id, $d) = each %{ $f->{defined} }) {
                my $m = $f->{foreign}{$id};
                next if defined $m && $by_module{$m} && !(defined $u->{module} && $u->{module} eq $m);    # a clause for another module
                my $n = $node{"$path\0$id"} ||= { unit => $path, id => $id, places => [], root => 0 };
                push @{ $n->{places} }, [$part, $d];
                $n->{root} = 1 if $HOOK{$id} || (defined $m && !$by_module{$m});    # a hook of Prolog or of a library
            }
            push @{ $u->{imports} }, map { my $d = $_; map { [$_, $d->{items}] } $resolve->($part, $d->{spec}) } grep { $_->{kind} ne 'include' } @{ $f->{loads} };
        }
        for my $part (@{ $u->{parts} }) { for (keys %{ $file{$part}{roots} }) { $node{"$path\0$_"}{root} = 1 if $node{"$path\0$_"} } }
        my @prefixes = map { @{ $file{$_}{prefixes} } } @{ $u->{parts} };
        my @suffixes = map { @{ $file{$_}{suffixes} || [] } } @{ $u->{parts} };
        $u->{suffix} = @suffixes ? do { my $p = join '|', map { quotemeta } @suffixes; qr/(?:$p)$/ } : undef;
        $u->{prefix} = @prefixes ? do { my $p = join '|', map { quotemeta } @prefixes; qr/^(?:$p)/ } : undef;
    }
    for my $key (sort keys %node) {
        my $n = $node{$key};
        my $u = $unit{ $n->{unit} };
        my ($name, $arity) = $n->{id} =~ m{^(.*)/(\d+)$}s;
        $n->{exported} = 1 if !defined $u->{module} || $u->{exports}{ $n->{id} };
        $n->{root} = 1 if $n->{exported} && $outside{$name};
        $n->{root} = 1 if ($u->{prefix} && $name =~ $u->{prefix}) || ($u->{suffix} && $name =~ $u->{suffix});
        push @{ $by_id{ $n->{id} } }, $key;
        push @{ $by_name{$name} }, [$key, $arity, $n];
    }

    # From uses to edges
    my $target;
    $target = sub {    # the nodes a call in a unit can mean
        my ($path, $id, $depth) = @_;
        my $u = $unit{$path};
        my @found = $node{"$path\0$id"} ? "$path\0$id" : ();
        for (@{ $u->{imports} || [] }) {
            my ($other, $items) = @$_;
            next if $items ? !grep { $_ eq $id } @$items : @found;
            if ($node{"$other\0$id"}) { push @found, "$other\0$id" if $node{"$other\0$id"}{exported} }
            elsif ($depth < 5 && $unit{$other} && $unit{$other}{exports}{$id}) { push @found, $target->($other, $id, $depth + 1) }
        }
        return @found;
    };
    my (%edges, %users);    # edges: from => { to => type }, types from weak to strong: write, data, call
    my %strength = (write => 1, data => 2, exact => 2, call => 3);
    for my $path (sort keys %unit) {
        my $u = $unit{$path};
        my %cache;
        for my $part (@{ $u->{parts} }) {
            for my $use (@{ $file{$part}{uses} }) {
                my ($from, $type, $name, $arity, $module, $line) = @$use;
                my $all_with_name = $by_name{$name} or next;
                my $id = "$name/$arity";
                my $start = $from =~ /^@/ ? $from : "$path\0$from";
                if ($from !~ /^@/ && !$node{$start}) {    # a clause for another module
                    my $m = $file{$part}{foreign}{$from};
                    ($start) = grep { $node{$_} } map { "$_\0$from" } @{ $by_module{$m} || [] } if defined $m;
                    $start = '@root' if !defined $start || !$node{$start};
                }
                my @to;
                if ($type eq 'call' || $type eq 'write') {
                    if (!defined $module) {
                        @to = @{ $cache{$id} ||= [$target->($path, $id, 0)] };
                        # unknown origin, e.g., a file that is loaded at runtime
                        @to = grep { $node{$_}{exported} } @{ $by_id{$id} || [] } if !@to && !main::built_in($id);
                    }
                    else {
                        @to = map { $target->($_, $id, 0) } @{ $by_module{$module} || [] };
                        @to = @{ $by_id{$id} || [] } if !@to;
                    }
                }
                else {
                    for (@$all_with_name) {
                        my ($key, $n_arity, $n) = @$_;
                        next if $type eq 'exact' ? $n_arity != $arity : $n_arity < $arity;
                        if ($n->{unit} ne $path && !defined $module) {
                            next if !$n->{exported};
                            # Name/Arity in a module that does not import the predicate is only a text, e.g., in a list of problems
                            next if $type eq 'exact' && !grep { $_ eq $key } @{ $cache{$id} ||= [$target->($path, $id, 0)] };
                        }
                        push @to, $key;
                    }
                }
                for (@to) {
                    my $old = $edges{$start}{$_};
                    next if $old && $strength{ $old->[0] } >= $strength{$type};
                    $edges{$start}{$_} = $users{$_}{$start} = [$type eq 'exact' ? 'data' : $type, $part, $line];
                }
            }
        }
    }

    my $reach = sub {
        my ($minimum, @todo) = @_;
        my %live = map { $_ => 1 } @todo;
        while (defined(my $from = pop @todo)) {
            for (keys %{ $edges{$from} || {} }) {
                next if $live{$_} || $strength{ $edges{$from}{$_}[0] } < $minimum;
                $live{$_} = 1;
                push @todo, $_;
            }
        }
        return \%live;
    };
    my @roots = ('@root', grep { $node{$_}{root} || $node{$_}{exported} } sort keys %node);
    my $live = $reach->(2, @roots, '@test');
    my $without_tests = $reach->(2, @roots);
    my $called = $reach->(3, @roots, '@test');

    my (%state, %places);
    for my $key (sort keys %node) {
        my $n = $node{$key};
        my ($kind, $text) = ('used', '');
        my %by = %{ $users{$key} || {} };
        delete $by{$key};
        my @readers = grep { $strength{ $by{$_}[0] } > 1 } sort keys %by;
        my $written = grep { $by{$_}[0] eq 'write' } keys %by;
        $written ||= $users{$key}{$key} && $users{$key}{$key}[0] eq 'write';
        my $is = $n->{exported} ? 'is exported but never used in this project' : 'is never used';
        $is = 'is never used in this project' if $n->{exported} && !defined $unit{ $n->{unit} }{module};
        my $dynamic = !grep { !$_->[1]{dynamic} } @{ $n->{places} };
        if ($n->{root}) { }
        elsif (!$live->{$key}) {
            $kind = 'dead';
            if (@readers) {
                my @names = map { /\0(.*)$/s ? $1 : $_ } @readers;
                $text = 'is only used by ' . join(', ', @names[0 .. ($#names > 2 ? 2 : $#names)]) . (@names > 3 ? ', ...' : '')
                      . (@names > 1 ? ', which are' : ', which is') . ' never used';
            }
            elsif ($written) { $text = 'is only changed (assert, retractall), but never read' }
            else { $text = $is . ($dynamic ? ' (only declared)' : '') }
        }
        elsif ($n->{exported} && !grep { $live->{$_} || /^@/ } @readers) {
            $kind = 'exported';
            $text = $is;
            $text .= ', only changed (assert, retractall)' if $written;
        }
        elsif (!$n->{exported} ? !$without_tests->{$key} : !grep { $_ ne '@test' && ($_ eq '@root' || $live->{$_}) } @readers) {
            next if grep { $_->[1]{test} || $_->[0] =~ m{test[^/]*$|/tests?/}i } @{ $n->{places} };
            $kind = 'tests';
            $text = 'is only used by tests';
        }
        elsif (!$n->{exported} && !$called->{$key}) {
            $kind = 'data';
            my ($where) = grep { $by{$_}[0] eq 'data' } @readers;
            $text = defined $where ? do { (my $p = $by{$where}[1]) =~ s{^\Q$root\E/}{}; "is never called, but its name occurs as data ($p:$by{$where}[2])" }
                                   : 'is only called by predicates whose names occur as data';
        }
        for (@{ $n->{places} }) {
            my ($part, $d) = @$_;
            my $place = "$part\0$n->{id}";
            # a predicate of an included file is only reported if this holds for all files that include it
            $places{$place} = { file => $part, line => $d->{line}, id => $n->{id}, lines => $d->{lines}, kind => $kind, text => $text }
                if !$places{$place} || $kind eq 'used';
        }
    }
    return { files => scalar @files, predicates => scalar(keys %places),
             found => [grep { $_->{kind} ne 'used' && ($all || $_->{kind} ne 'data') } values %places],
             data => scalar(grep { $_->{kind} eq 'data' } values %places) };
}

my $all = @ARGV && $ARGV[0] eq '--all' ? shift @ARGV : 0;
my $bbedit = defined $ENV{BB_DOC_NAME} && !@ARGV;
my $file = $bbedit ? $ENV{BB_DOC_PATH} : $ARGV[0];
if ($bbedit) {
    if (!defined $file || $file eq '') { message('Please save the document first: the project is the one of its folder.'); exit 1 }
    if ($file !~ /\.(?:pl|pro|plt)$/) { message('This script is for Prolog programs (.pl, .pro, .plt).'); exit 1 }
    # so that the lines match the text in the window
    applescript('with timeout of 5 seconds
        tell application "BBEdit"
            if modified of text document 1 then save text document 1
        end tell
    end timeout');
}
die "Usage: prolog_dead_code.pl [--all] FOLDER|FILE.pl\n" if !$bbedit && @ARGV != 1;
my $path = Cwd::abs_path($file);
if (!defined $path || !-e $path) { message("Cannot open $file"); exit 1 }
my $root = -d $path ? $path : main::project($path);
my $result = eval { dead_code($root, $all) };
if (!$result) { message($@ || "There are no Prolog files in $root"); exit 1 }

my %order = (dead => 0, exported => 1, tests => 2, data => 3);
my @found = @{ $result->{found} };
@found = grep { $_->{file} eq $path } @found if !$bbedit && !-d $path;
# the front document first
@found = sort { ($b->{file} eq $path) <=> ($a->{file} eq $path) || $a->{file} cmp $b->{file} || $order{ $a->{kind} } <=> $order{ $b->{kind} }
                || $a->{line} <=> $b->{line} || $a->{id} cmp $b->{id} } @found;
my $output = join '', map { sprintf "%s:%d:1: %s: %s %s\n", $_->{file}, $_->{line}, $_->{kind} eq 'dead' ? 'warning' : 'note', $_->{id}, $_->{text} } @found;
my %count;
$count{ $_->{kind} }++ for @found;
my $lines = 0;
$lines += $_->{lines} for grep { $_->{kind} eq 'dead' } @found;
$count{$_} ||= 0 for keys %order;
my $summary = "$result->{predicates} predicates in $result->{files} files: $count{dead} never used ($lines lines), $count{exported} only exported, "
            . "$count{tests} only used by tests" . ($all ? ", $count{data} only occur as data" : '');
if ($bbedit && @found) {
    my ($tool) = grep { -x } '/usr/local/bin/bbresults', '/opt/homebrew/bin/bbresults', '/Applications/BBEdit.app/Contents/Helpers/bbresults';
    if (!defined $tool) { message('bbresults was not found.'); exit 1 }
    open my $out, '|-', $tool, '--pattern', 'gcc' or die "bbresults: $!\n";
    print $out $output;
    close $out;
}
elsif ($bbedit) { message("No dead code found. $summary") }
else { print $output; print STDERR "$summary\n" }
