use v5.40;

use Cpanel::JSON::XS;
use Digest::SHA qw(sha256_hex);
use Fcntl qw(:DEFAULT :flock);
use File::Basename qw(dirname);
use File::Path qw(make_path);
use IO::Handle;

my $json = Cpanel::JSON::XS->new->utf8->canonical->allow_nonref->allow_dupkeys;

# Perl numbers would round doubles and large integers. Numbers travel as tagged
# strings instead, so their original text is written back.
sub decode ($data) {
    $json->decode($data);
    die "unsupported string in JSON\n" if $data =~ /\\u0001number:/;
    $data =~ s{
        (?<string> " (?: [^"\\]++ | \\. )*+ " )
        | (?<number> -? \d [\d.eE+-]* )
    }{ $+{string} // qq("\\u0001number:$+{number}") }gsex;
    return $json->decode($data);
}

sub encode ($value) {
    my $data = $json->encode($value);
    $data =~ s/"\\u0001number:([\d.eE+-]+)"/$1/g;
    return "$data\n";
}

sub same ($left, $right) { return encode($left) eq encode($right) }

sub is_object ($value) { return ref $value eq 'HASH' }

sub has_children ($value) { return is_object($value) && %$value }

sub read_file ($path) {
    return undef unless -e $path;
    die "expected a regular file at $path\n" unless -f $path;
    open my $file, '<:raw', $path or die "cannot read $path: $!\n";
    my $data = do { local $/; <$file> };
    die "cannot read $path: $!\n" if $file->error;
    return $data // '';
}

sub write_file ($path, $data) {
    my $temporary = "$path.tmp.$$";
    unlink $temporary;
    try {
        sysopen my $file, $temporary, O_WRONLY | O_CREAT | O_EXCL, 0600 or die "$!\n";
        print {$file} $data or die "$!\n";
        $file->flush && $file->sync && close $file or die "$!\n";
        rename $temporary, $path or die "$!\n";
        sysopen my $directory, dirname($path), O_RDONLY or die "$!\n";
        $directory->sync or die "$!\n";
    }
    catch ($error) {
        unlink $temporary;
        die "failed to save $path: $error";
    }
}

sub fingerprint ($data) { return defined $data ? sha256_hex($data) : '' }

sub changes ($old, $new) {
    my %changes;
    for my ($key, $value) (%$new) {
        if (has_children($value)) {
            my $nested = changes(is_object($old->{$key}) ? $old->{$key} : {}, $value);
            $changes{$key} = $nested if %$nested;
        }
        elsif (!exists $old->{$key} || !same($old->{$key}, $value)) {
            $changes{$key} = $value;
        }
    }
    return \%changes;
}

sub without ($current, $owned) {
    my %result = %$current;
    for my ($key, $value) (%$owned) {
        if (!has_children($value)) {
            delete $result{$key};
        }
        elsif (is_object($result{$key})) {
            $result{$key} = without($result{$key}, $value);
        }
        elsif (defined $result{$key}) {
            die "owned preference $key is no longer an object\n";
        }
    }
    return \%result;
}

sub merge ($current, $updates) {
    my %result = %$current;
    for my ($key, $value) (%$updates) {
        my $nested = is_object($value) && is_object($result{$key});
        $result{$key} = $nested ? merge($result{$key}, $value) : $value;
    }
    return \%result;
}

# Seeds need to know whether an interrupted write reached the profile. Managed
# values are reapplied anyway.
sub finish_pending ($record, $raw, $path) {
    return $record unless ref $record eq 'ARRAY' && @$record == 5 && $record->[0] eq 'pending';
    my (undef, $before, $after, $old, $new) = @$record;
    my $now = fingerprint($raw);
    return $old if $now eq $before;
    warn "helium-browser: $path changed after an interrupted update; keeping its values\n"
        if defined $raw && $now ne $after;
    return $new;
}

sub owned_values ($record, $mode, $target) {
    return $mode eq 'seed' ? {} : $record if is_object($record);
    die "invalid preferences state record\n"
        unless ref $record eq 'ARRAY' && @$record == 3 && is_object($record->[2]);
    my ($old_mode, $old_target, $declaration) = @$record;
    return $old_mode eq $mode && $old_target eq $target ? $declaration : {};
}

sub reconcile ($path, $state, $mode, $desired) {
    make_path(dirname($path));
    my $raw = read_file($path);
    my $saved = read_file($state);

    utf8::decode(my $target = $path);
    my $record = $mode eq 'local-state' ? $desired : [$mode, $target, $desired];
    my $previous = finish_pending(defined $saved ? decode($saved) : {}, $raw, $path);

    my $fresh_profile = !defined $raw;
    $previous = {} if $mode eq 'seed' && $fresh_profile;

    unless ($mode eq 'seed' && same($previous, $record)) {
        my $owned = owned_values($previous, $mode, $target);
        my $current = defined $raw ? decode($raw) : {};
        die "expected one preferences object\n" unless is_object($current);

        my $updated =
            $mode eq 'seed'
            ? merge($current, changes($owned, $desired))
            : merge(without($current, $owned), $desired);

        if ($fresh_profile || !same($current, $updated)) {
            my $data = encode($updated);
            my $pending = ['pending', fingerprint($raw), fingerprint($data), $previous, $record];
            write_file($state, encode($pending)) if $mode eq 'seed';
            write_file($path, $data);
        }
    }

    my $data = encode($record);
    write_file($state, $data) unless defined $saved && $saved eq $data;
}

my ($config, $plan) = @ARGV;
my $records = "$config/.helium-browser-flake";
make_path($records);
sysopen my $lock, $records, O_RDONLY or die "helium-browser: cannot open $records: $!\n";
flock $lock, LOCK_EX or die "helium-browser: cannot lock $records: $!\n";

for my $entry (decode(read_file($plan))->@*) {
    utf8::encode(my $name = $entry->{target});
    my $path = "$config/$name";
    try {
        reconcile($path, "$records/$entry->{state}.json", $entry->{mode}, $entry->{desired});
    }
    catch ($error) {
        die "helium-browser: failed to reconcile $path: $error";
    }
}
