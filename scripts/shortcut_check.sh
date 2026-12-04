#!/usr/bin/env bash
# The shortcut check of the full-execution rule, the preflight `shortcut` gate's check:
#   scripts/shortcut_check.sh [--repo DIR] BASE HEAD     exit 1 when an added line lacks its citation
# It reads `git diff -U3 BASE...HEAD` and prints every ADDED line that is a refusal arm in a
# `*/tests/*.das` test (any folder's), a line of a known-difference or skip list, or an UNKNOWN in
# a .md or .txt, unless the line or one of the 3 diff lines above it carries a citation:
#   spec: <path>:<line>        the normative text that specifies the refusal / difference
#   queue row <N>              the fix-queue row that converts it later
#   clang refuses              clang itself rejects this input
#   probe: <path|command>      for an UNKNOWN only: the probe that would settle it
# The last line is `shortcut-check BASE...HEAD: N uncited line(s)`.
set -uo pipefail
repo=.
if [ "${1:-}" = --repo ]; then
    [ $# -ge 2 ] || { echo "usage: shortcut_check.sh [--repo DIR] BASE HEAD" >&2; exit 1; }
    repo="$2"; shift 2
fi
[ $# -eq 2 ] || { echo "usage: shortcut_check.sh [--repo DIR] BASE HEAD" >&2; exit 1; }
# the trailing `x` keeps the diff's own trailing newlines through the command substitution
diff=$(git -C "$repo" diff -U3 "$1...$2" && echo x) || exit 1
diff="${diff%x}"
# perl reads the diff as UTF-8 text and splits it into lines at every line break a text line can hold
printf '%s' "$diff" | exec perl -CSDA -e '
use strict;
use warnings;
my ($base, $head) = @ARGV;
my $all = do { local $/; <STDIN> };
$all = "" unless defined $all;
my @lines = split /\r\n|[\n\r\x0b\x0c\x1c\x1d\x1e\x85\x{2028}\x{2029}]/, $all, -1;
pop @lines if @lines && $lines[-1] eq "";
my $cite = qr/spec:\s*\S+:\d+|queue row \d+|clang refuses/i;
my $probe = qr/probe:\s*\S+/i;
my $refusal = qr/\brejects\s*\(|\.ok\s*,\s*false|success\s*\(\s*!\s*\w+\.ok|\brefuses?\s*\(/;
my $lists = qr/(compare\/pp\/(known_differences|implementation_defined|reference_failures)\.txt|suites\/[^\/]+\/skip\.txt)$/;
my $tests = qr/(^|\/)tests\/.*\.das$/;
my (@bad, $path, @window);
my $lineno = 0;
for my $raw (@lines) {
    if (substr($raw, 0, 4) eq "+++ ") {
        # git ends a header naming a path with a space with a tab, and quotes one with a byte past
        # ASCII, a quote or a backslash, C-style with octal escapes of its UTF-8 bytes
        my $header = substr($raw, 4);
        $header =~ s/\t+\z//;
        if ($header =~ /\A"(.*)"\z/s) {
            my %named = (n => "\n", t => "\t", a => "\a", b => "\b", f => "\f", r => "\r", v => "\x0b");
            ($header = $1) =~ s{\\([0-7]{3}|.)}{length($1) == 3 ? chr(oct($1)) : ($named{$1} // $1)}ge;
            utf8::decode($header);
        }
        $path = substr($header, 0, 2) eq "b/" ? substr($header, 2) : undef;
        @window = ();
        next;
    }
    if (substr($raw, 0, 2) eq "@@") {
        $lineno = $raw =~ /\+(\d+)/ ? $1 - 1 : 0;
        @window = ();
        next;
    }
    # the `\ No newline at end of file` marker git writes is no line of either file
    next if !defined $path || substr($raw, 0, 3) eq "---" || substr($raw, 0, 1) eq "\\";
    next if substr($raw, 0, 1) eq "-";
    $lineno++;
    my $text = length($raw) ? substr($raw, 1) : "";
    my @last = @window > 3 ? @window[-3 .. -1] : @window;
    my $ctx = join " ", @last, $text;
    push @window, $text;
    next unless substr($raw, 0, 1) eq "+";
    my $why;
    if ($path =~ $tests && $text =~ $refusal && $text !~ /^\s*def\s/ && $ctx !~ $cite) {
        $why = "new refusal arm without `spec: <file>:<line>` / `queue row N` / `clang refuses`";
    } elsif ($path =~ $lists && $text =~ /\S/ && $text !~ /^\s*#/ && $ctx !~ $cite) {
        $why = "new list line without `spec:` / `queue row N` / `clang refuses`";
    } elsif ($text =~ /(?<![\w.])UNKNOWN(?![\w(.])/ && $path =~ /\.(md|txt)\z/ && $ctx !~ $probe) {
        $why = "UNKNOWN without `probe: ...`";
    }
    if (defined $why) {
        (my $shown = $text) =~ s/^\s+|\s+\z//g;
        push @bad, "$path:$lineno: $why\n    " . substr($shown, 0, 160);
    }
}
print "$_\n" for @bad;
print "shortcut-check $base...$head: " . scalar(@bad) . " uncited line(s)\n";
exit(@bad ? 1 : 0);
' "$1" "$2"
