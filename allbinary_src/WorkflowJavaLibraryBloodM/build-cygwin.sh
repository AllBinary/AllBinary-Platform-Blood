#!/usr/bin/env bash

# Builds and runs the Blood functions the Blood converter generated (converter/blood, the Blood own converter: the XSL
# writes the terms of a small Java statement and expression language and BloodProgramGenerator writes them as Blood
# functions; a converted file has one class after the other, each after a line "//@class TermName kind"). The runtime
# (the hand written jr.blood and the converted Java library classes of J2SEForBloodLibraryBloodM), the Blood sources of
# the dependencies (META-INF/blood/src of their jars) and this project are joined into one Blood package (namespace jp):
# only one dependency file per simple name is used (an org/allbinary one first, then a module that is not a
# No*/Null*/None* stub, as for GNU Awk), a dependency file with the name of a project file is replaced by it, and each
# class goes to a file of its own (a later class of one name wins: project over dependency over runtime). Then this script
# writes jsel.blood (a constant Z_name_N for every instance method selector the classes declare: //@sel lines),
# jfld.blood (a constant Q_name for every field: //@fld lines) and jroot.blood (the class number constants K_<class> of
# every class in name order, jroot_init with the tables of their names, kinds, descriptor functions and static
# initializers, jroot_defaults and main). blood check checks the whole package (every function, also the ones no call
# reaches: a syntax error, an unknown function, constant, local or class, a type error or a wrong argument count fails),
# blood build compiles it (LLVM, linked with lld-link and the installed MSVC), then the program runs every static
# initializer (the static initializer of every class and interface in name order), printing "Blood static initializers
# run: N (K left an exception)" and a line for each one that left a Java exception (reset). An error that is no Java
# exception (Blood error:), a trap or a crash fails. This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error
# compiler: blood.exe; flags: the timeout in seconds of the check and build and of the run

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
compiler="$(cygpath -w "$6")"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}"
run_seconds="${compiler_flags[0]:-900}"
# The MSVC environment blood's linker (lld-link) needs: ucrt.lib, vcruntime.lib and the Windows SDK
vcvars="${BLOOD_VCVARS:-C:\\Program Files (x86)\\Microsoft Visual Studio\\2022\\BuildTools\\VC\\Auxiliary\\Build\\vcvars64.bat}"

if [ ! -d "$source_dir" ]; then
    echo "No Blood sources: $source_dir"
    exit 0
fi
rm -rf "$output_dir" "$object_dir"
mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$object_dir"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"

# A temporary folder for the package, blood's cache and store (one per build: builds running at the same time do not
# share them) and jcheck.exe
system_dir="$(mktemp -d "${TMPDIR:-/tmp}/bloodXXXXXX")"
trap 'rm -rf "$system_dir"' EXIT
mkdir -p "$system_dir/p" "$system_dir/cache"

# One perl run (few processes: each Cygwin process start is slow) joins the package in system_dir/p:
# - the files in order: R the runtime, D the dependencies, P the project. Of a dependency file more dependency modules have,
#   the one of a module that is not a No*/Null*/None* stub, else the one with more methods (as for GNU Awk); only one
#   dependency file per simple name (an org/allbinary one first) and none with the name of a project file.
# - each class to a file of its own (a later class of one name replaces an earlier one: project over dependency over
#   runtime); a hand written runtime file (no //@class line) is one file. Every file starts with namespace jp.
# - jsel.blood: a constant for every instance method selector the classes declare (//@sel) and the ones the runtime
#   sends; jfld.blood: one for every field (//@fld).
# - jroot.blood: the class numbers, jroot_init (names, kinds, descriptor and static initializer tables), jroot_defaults
#   and main.
perl -e '
    use strict;
    my ($source, $dependency, $runtime, $object, $classes) = @ARGV;
    sub files {
        my ($root) = @_;
        my @found;
        my @stack = ("");
        while (@stack) {
            my $relative = shift @stack;
            my $path = $relative eq "" ? $root : "$root/$relative";
            if (-d $path) {
                opendir(my $dir, $path) or next;
                push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($dir);
                closedir($dir);
            } elsif ($relative =~ /\.blood$/) {
                push @found, $relative;
            }
        }
        return sort @found;
    }
    sub simple { my ($p) = @_; $p =~ s{.*/}{}; return $p; }
    sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
    sub members {
        my ($file) = @_;
        open(my $in, "<", $file) or return 0;
        my $count = 0;
        while (my $line = <$in>) { $count++ if $line =~ /^\/\/\@sel /; }
        close($in);
        return $count;
    }
    my @order;
    push @order, map { ["R", "$runtime/$_"] } files($runtime);
    # The dependency files: src, replaced by the chosen module copy when more modules have the file
    my %path;
    if (-d "$dependency/src") {
        $path{$_} = "$dependency/src/$_" for files("$dependency/src");
    }
    if (-d "$dependency/modules") {
        my %candidates;
        opendir(my $dir, "$dependency/modules");
        my @modules = sort grep { !/^\./ && -d "$dependency/modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@modules) {
            push @{$candidates{$_}}, $module for files("$dependency/modules/$module");
        }
        open(my $log, ">", "$object/duplicate-modules.txt");
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$dependency/modules/$module/$relative") > members("$dependency/modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print $log "blood duplicate file $relative: using $best (of @list)\n";
            $path{$relative} = "$dependency/modules/$best/$relative";
        }
        close($log);
    }
    my @project = files($source);
    my %projectNames = map { simple($_) => 1 } @project;
    my (%seen, @skipped);
    for my $relative (sort { (($a =~ m{^org/allbinary/}) ? 0 : 1) <=> (($b =~ m{^org/allbinary/}) ? 0 : 1) or $a cmp $b } keys %path) {
        my $name = simple($relative);
        if ($projectNames{$name} || $seen{$name}++) { push @skipped, $relative; next; }
        push @order, ["D", $path{$relative}];
    }
    push @order, map { ["P", "$source/$_"] } @project;
    print "Blood files: " . scalar(@project) . "\n";
    if (@skipped) {
        print "Blood dependency files not used (same simple name as a used or project file): " . scalar(@skipped) . "\n";
    }
    # The classes
    my (%text, %kind, %plain);
    for my $entry (@order) {
        my ($fileKind, $file) = @$entry;
        open(my $in, "<", $file) or next;
        my ($current, $marked, $plainText) = (undef, 0, "");
        while (my $line = <$in>) {
            $line =~ s/\r?\n$//;
            if ($line =~ /^\/\/\@class (\S+) (\S+)/) {
                $current = $1;
                $marked = 1;
                $text{$current} = "";
                $kind{$current} = $2;
            }
            if (defined $current) {
                $text{$current} .= "$line\n";
            } elsif (!$marked) {
                $plainText .= "$line\n";
            }
        }
        close($in);
        if (!$marked && $fileKind eq "R") {
            $plain{simple($file)} = $plainText;
        }
    }
    my (%selectors, %fields);
    # The selectors the runtime sends (jr.blood): toString, iterator, hasNext, next, toArray, getMessage
    $selectors{$_} = 1 for qw(Z_jm__toString_0 Z_jm__iterator_0 Z_jm__hasNext_0 Z_jm__next_0 Z_jm__toArray_0 Z_jm__getMessage_0);
    my $k = 0;
    for my $name (sort keys %plain) {
        my $file = "r" . (++$k) . ".blood";
        open(my $out, ">", "$classes/$file") or die "cannot write $name";
        print $out "namespace jp\n\n" . $plain{$name};
        close($out);
    }
    my @names = sort keys %text;
    $k = 0;
    for my $name (@names) {
        my $file = "c" . (++$k) . ".blood";
        open(my $out, ">", "$classes/$file") or die "cannot write $name";
        print $out "namespace jp\n" . $text{$name};
        close($out);
        for my $line (split /\n/, $text{$name}) {
            $selectors{$1} = 1 if $line =~ /^\/\/\@sel (\S+)/;
            $fields{$1} = 1 if $line =~ /^\/\/\@fld (\S+)/;
        }
    }
    open(my $sel, ">", "$classes/jsel.blood");
    print $sel "namespace jp\n\n// The instance method selectors of the program (written by build-cygwin.sh)\n";
    my $n = 0;
    printf $sel "const %s: i64 = %d\n", $_, ++$n for sort keys %selectors;
    close($sel);
    open(my $fld, ">", "$classes/jfld.blood");
    print $fld "namespace jp\n\n// The fields of the program (written by build-cygwin.sh)\n";
    $n = 0;
    printf $fld "const %s: i64 = %d\n", $_, ++$n for sort keys %fields;
    close($fld);
    open(my $list, ">", "$object/classes.txt");
    print $list "$_\t$kind{$_}\n" for @names;
    close($list);
    print "Blood classes: " . scalar(@names) . "\n";
    sub encode {
        my ($name) = @_;
        my $result = "";
        for my $c (split //, $name) {
            if ($c =~ /[A-Za-z0-9]/) { $result .= $c; }
            elsif ($c eq "_") { $result .= "__"; }
            else { $result .= sprintf("_u%x_", ord($c)); }
        }
        return $result;
    }
    # The encoded class name in the names of a class (BloodNames.classPart): an encoded name over 100 characters is its
    # first 88 characters, _x and the FNV-1a hash of the whole encoded name (8 hex digits), so K_, jdesc_, jsd_ and
    # s_<class>_m_jclinit_0 stay within the 128 bytes of a Blood identifier
    sub classpart {
        my ($name) = @_;
        my $encoded = encode($name);
        return $encoded if length($encoded) <= 100;
        my $hash = 0x811c9dc5;
        for my $c (split //, $encoded) {
            $hash ^= ord($c);
            $hash = ($hash * 0x01000193) & 0xffffffff;
        }
        return substr($encoded, 0, 88) . "_x" . sprintf("%08x", $hash);
    }
    sub quoted { my ($s) = @_; $s =~ s/\\/\\\\/g; $s =~ s/"/\\"/g; $s =~ s/\$/\$\$/g; return "\"$s\""; }
    open(my $root, ">", "$classes/jroot.blood");
    print $root "namespace jp\n\n// The root of the check program (written by build-cygwin.sh): every class of the program in name order\n\n";
    $k = 0;
    for my $name (@names) {
        print $root "const K_" . classpart($name) . ": u64 = $k\n";
        $k++;
    }
    print $root "const JROOT_COUNT: u64 = $k\n\nfn jroot_init(mut rt: Rt) {\n    rt.names = [\n";
    print $root "        " . quoted($_) . ",\n" for @names;
    print $root "    ]\n    rt.kinds = [\n";
    print $root "        " . quoted($kind{$_}) . ",\n" for @names;
    print $root "    ]\n";
    # The descriptor and static initializer tables in functions of 50 entries each: one function with an entry (a function
    # value) for every class made blood\x27s ownership check of the whole package about 20 times slower (264 s instead of
    # 12 s for 529 classes)
    my @entries;
    push @entries, "    rt.dmk.push(jdesc_" . classpart($_) . ")\n" for @names;
    for my $name (@names) {
        my $clinit = "s_" . classpart($name) . "_m_jclinit_0";
        if (($kind{$name} eq "class" || $kind{$name} eq "interface") && $text{$name} =~ /^fn \Q$clinit\E\(mut rt: Rt\)/m) {
            push @entries, "    rt.cmk.push($clinit)\n";
        } else {
            push @entries, "    rt.cmk.push(jr_no_clinit)\n";
        }
    }
    my @parts;
    while (@entries) {
        my @part = splice(@entries, 0, 50);
        push @parts, join("", @part);
        print $root "    jroot_init_" . scalar(@parts) . "(mut rt)\n";
    }
    print $root "}\n";
    for my $p (1..scalar(@parts)) {
        print $root "\nfn jroot_init_$p(mut rt: Rt) {\n" . $parts[$p - 1] . "}\n";
    }
    print $root "\nfn jroot_defaults(mut rt: Rt) {\n";
    for my $name (@names) {
        print $root "    jsd_" . classpart($name) . "(mut rt)\n";
    }
    print $root "}\n\npub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError } {\n";
    print $root "    let rt: Rt = jr_new_rt(JROOT_COUNT)\n    jroot_init(mut rt)\n    jroot_defaults(mut rt)\n";
    print $root "    let code: u8 = jr_run_all(mut rt)\n    std.sys.Stdio.write_out(rt.out.view_of())?\n    code\n}\n";
    close($root);
    open(my $package, ">", "$classes/package.blood");
    print $package "Package {\n    name: \"jp\"\n    entry: \"jp.main\"\n}\n";
    close($package);
' "$source_dir" "$dependency_dir" "$runtime_dir" "$object_dir" "$system_dir/p"

# blood check (the whole package) and blood build, in the MSVC environment, with the cache and store in system_dir
cat > "$system_dir/bcheck.bat" <<EOF
@echo off
call "$vcvars" >nul
set BLOOD_CACHE_DIR=$(cygpath -w "$system_dir/cache")
set BLOOD_DB=$(cygpath -w "$system_dir/cache/db")
cd /d $(cygpath -w "$system_dir/p")
"$compiler" --no-color check
if errorlevel 1 exit /b 1
"$compiler" --no-color build --dev -o $(cygpath -w "$system_dir/jcheck.exe")
exit /b %ERRORLEVEL%
EOF
compile_start=$(date +%s)
timeout "$run_seconds" cmd /c "$(cygpath -w "$system_dir/bcheck.bat")" > "$object_dir/blood.log" 2>&1 < /dev/null
compile_status=$?
echo "Blood check and build: exit $compile_status ($(( $(date +%s) - compile_start )) s)"
program="$system_dir/jcheck.exe"
if [ "$compile_status" != "0" ] || [ ! -f "$program" ] || grep -q -E '(rejected|refused|^error)' "$object_dir/blood.log"; then
    # The errors: the file and line (file names are the joined class files c<N>.blood of classes.txt) and the message
    grep -v -E '^\s*$' "$object_dir/blood.log" | head -160
    echo "Blood errors: $(grep -c -E '(rejected|^error)' "$object_dir/blood.log")"
    echo "Blood check exit $compile_status"
    echo "Blood build failed: $artifact" >&2
    if [ "$fail_on_error" = "true" ]; then
        exit 1
    fi
    exit 0
fi
output="$(cd "$system_dir" && timeout "$run_seconds" "$program" 2>&1 < /dev/null)"
status=$?
echo "$output" | grep -v -E '^\s*$' | head -400
if [ "$status" = "0" ] && echo "$output" | grep -q '^Blood static initializers run: ' && ! echo "$output" | grep -q -E '^Blood error: |blood (trap|crash|failure)'; then
    # The counts again with the module name (a parallel Maven build interleaves the output of two modules)
    echo "Blood checked: $artifact ($(echo "$output" | grep '^Blood static initializers run: ' | tail -1 | sed 's/^Blood static initializers run: //'))"
    exit 0
fi
echo "Blood check exit $status"
echo "Blood build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
