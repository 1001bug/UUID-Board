use Mojolicious::Lite -signatures;
use Mojo::SQLite;
use Mojo::JSON qw(decode_json encode_json);
use warnings FATAL => 'all';
use UUID           qw(uuid parse);
use Time::Duration qw(ago concise);
use HTML::Entities;
use POSIX qw(strftime);

use Mojo::Util  qw(secure_compare);
use Digest::SHA qw(hmac_sha256_hex sha1_hex sha256_hex hmac_sha1_hex hmac_sha1);
use Mojo::Cache;

use Imager;

use IPC::Run3;
use Mojo::File;

use Mojo::EventEmitter;

use Time::HiRes ();

#new USER ID
use Crypt::URandom        qw( urandom );
use MIME::Base64::URLSafe ();

# REQUIREMENTS
# Cpanel::JSON::XS
# cpanm UUID Imager Imager::File::JPEG Imager::File::PNG Imager::File::WEBP Mojolicious::Plugin::StaticCache
# sudo dnf install libpng-devel libwebp-devel libjpeg-devel
# ffmpeg
# dnf install https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm
# ? dnf config-manager --set-enabled fedora-cisco-openh264
# dnf clean all
# yum install ffmpeg
#
# cpanm SVG::Barcode::QRCode
# yum install qrencode-devel
#
# SWAP
#  btrfs subvolume create /var/swap
#  btrfs filesystem mkswapfile --size 4G /var/swap/swapfile
#  vi /etc/fstab: /var/swap/swapfile none swap sw 0 0
#  swapon -a
#  swapon --show

plugin 'Config';
plugin 'TagHelpers';
plugin(
    'StaticCache' => { even_in_dev => 0, cache_control => 'private, max-age=86400, immutable' } );

#https://mojolicious.io/blog/2018/12/02/automatic-reload-for-rapid-development/
#plugin 'AutoReload';

my $version                = int( time() / 3600 ) * 3600;
my $last_modified          = Mojo::Date->new($version);
my $db_file                = app->config('database')->{dsn};
my $title                  = app->config('global')->{title};                    #"Byte Me Board";
my $home                   = app->config('global')->{home};
my $srv_title              = app->config('global')->{srv};
my $cookie_name            = app->config('global')->{cookie_name};
my $cookie_domain          = app->config('global')->{cookie_domain};
my $cookie_secrets         = app->config('global')->{cookie_secrets};
my $sign_restricted_secret = app->config('global')->{sign_restricted_secret};
my $sign_regular_secret    = app->config('global')->{sign_regular_secret};

my $rename_length     = app->config('limits')->{rename_length};
my $msg_length        = app->config('limits')->{msg_length};
my $image_size        = app->config('limits')->{image_size};
my $audio_size        = app->config('limits')->{audio_size};
my $audio_length      = app->config('limits')->{audio_length};
my $image_cache       = app->config('limits')->{image_cache};
my $image_scale_px    = app->config('limits')->{image_scale_px};
my $records_num_limit = app->config('limits')->{records_num};
my $storage_days      = app->config('limits')->{storage_days};
my $storage_cleanup   = app->config('limits')->{storage_cleanup};
my $pwa_app_id        = app->config('pwa')->{id};
my $stranger_password = app->config('stranger')->{password} // '';
my $stranger_ua       = app->config('stranger')->{ua};
my $welcome_secrets   = app->config('stranger')->{welcome_secrets} // ();
my $storage_limit     = $storage_days * 24 * 60 * 60;                       #2 Week

#my $storage_limit = 40 * 60; #2 Week
my $srv_author_id = '000000000000';
my $srv_thread_id = '00000000-0000-0000-0000-000000000000';
my $rnd_thread_id = uuid();

my $vapidPubKey                = app->config('vapid')->{publicKey};
my %author_bytes_hash          = ();
my $welcome_rate_limit_last_ts = 0;

my $cache = Mojo::Cache->new( max_keys => $image_cache );

my @bip39words = ();
my %bip39idx   = ();
my %bip39idx4  = ();

my $emitter;

my $thread_id__re       = qr/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
my $thread_id_short__re = qr/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}$/i;

# author_id is base64url string filtered to have no [-_]
my $author_id_bytes =
  8;    # 8 and up is good enogh (unpack n8 gives 4 elements to calc hue/sat/lgt/icn
my $author_id__re = qr/^[A-Za-z0-9]{10,12}$/
  ; # be carefull - hardcoded length 11-12 chars - this should be synced with $author_id_bytes size (online check https://devtoollab.com/tools/base64-size-calculator)
my $author_id_signed__re = qr/^[A-Za-z0-9]{10,12}--[0-9a-f]{64}$/;

my $url_validator = qr/
    ^
    https?:\/\/
    (?:[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}
    (?:\/[a-zA-Z0-9\-._~%!\$&'()*+,;=:\@]*)*
    (?:\?(?:[a-zA-Z0-9\-._~=&+;\/?]|%[0-9A-Fa-f]{2})*)?
$
    /x;

app->routes->add_type( author_re => qr/[0-9a-f]{12}/i );
app->routes->add_type(
    thread_re => qr/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i );
app->routes->add_type( thread_sign_re =>
      qr/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-[0-9a-f]{12}/i );
app->routes->add_type( thread_idx_re => qr/\d+/ );       #NEW WAY
app->routes->add_type( seq_id_re     => qr/[0-9]+/i );

#openssl rand -base64 128
app->secrets($cookie_secrets);
app->sessions->cookie_name($cookie_name);
app->sessions->default_expiration( $storage_limit * 4 );
app->sessions->secure( app->mode eq 'production' );

#Safari cold restart cookie problem
#app->sessions->samesite('Strict');
app->sessions->samesite('Lax');
app->sessions->cookie_path('/');
app->sessions->cookie_domain($cookie_domain);

app->static->prefix("/static/$version");

app->hook(
    before_server_start => sub {
        my ( $server, $app ) = @_;



        # DO NOT FORGET TO SET SECRETS WITH at list `openssl rand -hex 64`
        return ( 1 / 0 ) unless (@$cookie_secrets);

        for my $s (@$cookie_secrets) {
            return ( 1 / 0 ) if length($s) < 64;
        }
        return ( 1 / 0 ) if !defined($sign_regular_secret) || length($sign_regular_secret) < 64;
        return ( 1 / 0 ) if !defined($sign_restricted_secret) || length($sign_restricted_secret) < 64;


        $version = time();
        $app->log->info( 'before_server_start... ' . $version );

        my $path    = app->home->child( app->config('database')->{bip39wl} );
        my $bip39wl = $path->slurp;
        @bip39words = split /\n/, $bip39wl;

        app->log->info( "Loaded " . scalar(@bip39words) . " words" );
        app->{bip39words} = \@bip39words;

        @bip39idx{@bip39words} = ( 0 .. $#bip39words );

        @bip39idx4{ map { substr( $_, 0, 4 ) } @bip39words } = ( 0 .. $#bip39words );

        $emitter = Mojo::EventEmitter->new;

        $emitter->on(
            error => sub ( $e, $err ) {
                warn "EVENT Caught an error: $err";
            }
        );

        cleanup_task(1);

    }
);

app->hook(
    after_dispatch => sub ($c) {
        my $name = $c->match->endpoint ? $c->match->endpoint->name : 'unknown';
        $c->app->log->debug( "ROUTE: " . $name );
    }
);

app->hook(
    before_dispatch => sub {
        my $c = shift;

        if ( my $prefix = $c->req->headers->header('X-Forwarded-Prefix') ) {
            $c->req->url->base->path($prefix);
            $c->log->debug( 'SET PREFIX BY X-Forwarded-Prefix: ' . $prefix );
        }

        $c->stash( 'version', $version );
        $c->stash( 'title',   $title );
        $c->stash( 'home' => $home );
        $c->stash( 'srv_title',     $srv_title );
        $c->stash( 'msg_length',    $msg_length );
        $c->stash( 'rename_length', $rename_length );

        $c->stash( 'records_num_limit', $records_num_limit );
        $c->stash( 'storage_days',      $storage_days );

        $c->stash( 'srv_thread_id', $srv_thread_id );

        #$c->stash('srv_thread_id_short', $srv_thread_id_short);
        $c->stash( 'srv_author_id', $srv_author_id );

        $c->stash( 'vapidPubKey', $vapidPubKey );

        $c->stash( 'pwa_app_id', $pwa_app_id );

        $c->stash( 'image_size_limit',   $image_size );
        $c->stash( 'audio_size_limit',   $audio_size );
        $c->stash( 'audio_length_limit', $audio_length );

        $c->stash( 'timestamp', time_ms() );

        #$c->stash(debug_console => (app->mode ne 'production'));
        $c->stash( 'debug_console', 0 );

    }
);

# new_message:   thread_id, from author_id, seq, epoch
# new_reaction:  thread_id, from author_id, to author_id, seq, epoch, type, new_value, htmlFragment "notification block svg+color-vars"
# new_join:      thread_id, author_id, htmlFragment "notification block svg+color-vars"
#
# EventSource -> connected -> fetch_once (SSE mode)
# EventSource -> disconnected -> reconnect -> connected -> fetch_once (SSE mode)
# EventSource -> error/timeout/reconnect-retry-excided -> fetch poll  (fallback mode)
# mode to footer

# my new message -> post -> lock form -> got SSE new_msg -> fetch_once -> unlock (SSE mode)
# my new message -> post -> lock form -> fetch_once -> unlock                    (fallback mode)
# my new change  -> post -> on reply exit counters (my change to message)  (ANY mode)
# stranger new change  -> got SSE new_change -> fetch_by_id -> replace DIV.msg (someone change to message) (SSE mode)
# stranger new message -> got SSE new_msg -> fetch_once    (SSE mode)
# stranger new message -> setTimeout -> fetch_once         (fallback mode)
# any got /events route -> send SSE new_visitor

# post message -> on success -> reset form -> setTimeout fetchOnce -> got SSE new_msg -> clearTimeout
# need new route for htmlFragment of ONE certain message (actions replace)

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------
helper 'sqlite' => sub {
    state $s    = Mojo::SQLite->new($db_file);    #"sqlite:$DB_FILE");
    state $init = $s->on(
        connection => sub ( $sql, $dbh ) {

            #   $DBH->do('PRAGMA journal_mode = WAL');
            #   $dbh->do('PRAGMA busy_timeout = 2000');
            $dbh->do('PRAGMA foreign_keys = ON');
            $dbh->sqlite_busy_timeout(2000);
        }
    );
    return $s;
};

#app->sqlite->migrations->from_file('/path/to/migrations.sql')->migrate;
app->sqlite->migrations->from_string(<<'EOF')->migrate;
-- 1 up

CREATE TABLE IF NOT EXISTS threads
(
    thread TEXT PRIMARY KEY,
    seq INTEGER NOT NULL DEFAULT 0,
    lck INTEGER DEFAULT (0) NOT NULL
);

CREATE TABLE IF NOT EXISTS messages
(
    seq INTEGER NOT NULL,
    thread TEXT,
    author_id TEXT,
    content TEXT,
    epoch INTEGER,
    reply_to INTEGER,
    action_check INTEGER DEFAULT (0) NOT NULL,
    action_up INTEGER DEFAULT (0) NOT NULL,
    action_down INTEGER DEFAULT (0) NOT NULL,
    action_sat INTEGER DEFAULT (0) NOT NULL,
    action_dissat INTEGER DEFAULT (0) NOT NULL,
    device TEXT, media BLOB, nickname TEXT,
    media_type INTEGER DEFAULT (0) NOT NULL,
    PRIMARY KEY (thread, seq)
);

-- 1 down
DROP TABLE messages;
DROP TABLE threads;

EOF

helper 'event.new_message' => sub( $c, $data ) {

    my $msg = +{
        author_id => $data->{author_id},
        thread_id => $data->{thread_id},
        json      => encode_json( { %$data, type => 'new_message' } ),
        html      => undef,
    };
    $emitter->emit( sse_log => $msg );

    my $ua        = $c->app->ua;
    my $url       = 'https://api.pushover.net/1/messages.json';    #$config->{api_url};
    my $api_token = 'aqrvmjeuhtq8xaghbx4obbm9yd5635';
    my $user_key  = 'u5unuv6x6w2rrx5mv2vzza2yzhppch';
    my $from      = $data->{nickname} // $data->{author_id};
    my $thread_id = $data->{thread_id};

    #use LWP::UserAgent;
    #use Mozilla::CA;

    $ua->post_p(
        $url => json => {
            token   => $api_token,
            user    => $user_key,
            title   => $from,
            message => "New message from $from on $thread_id",
        }
    );

};
helper 'event.new_reaction' => sub( $c, $data ) {
    my $msg = +{
        author_id => $data->{author_id},
        thread_id => $data->{thread_id},
        json      => encode_json( { %$data, type => 'new_reaction' } ),
        html      => $c->render_to_string( 'sse', type => 'new_reaction', %{$data} ),
    };
    $emitter->emit( sse_log => $msg );

};
helper 'event.new_join' => sub( $c, $data ) {
    my $msg = +{
        author_id => $data->{author_id},
        thread_id => $data->{thread_id},
        json      => encode_json( { %$data, type => 'new_join' } ),
        html      => $c->render_to_string(
            'sse',
            type      => 'new_join',
            new_value => undef,
            count     => undef,
            action    => undef,
            index     => undef,
            %{$data}
        ),
    };
    $emitter->emit( sse_log => $msg );

};

helper 'event.new_clear' => sub( $c, $data ) {
    my $msg = +{
        author_id => $data->{author_id},
        thread_id => $data->{thread_id},
        json      => encode_json( { %$data, type => 'new_clear' } ),
        html      => $c->render_to_string(
            'sse',
            type      => 'new_clear',
            new_value => undef,
            count     => undef,
            action    => undef,
            index     => undef,
            %{$data}
        ),
    };
    $emitter->emit( sse_log => $msg );
};

helper 'event.new_lock' => sub( $c, $data ) {
    my $msg = +{
        author_id => $data->{author_id},
        thread_id => $data->{thread_id},
        json      => encode_json( { %$data, type => 'new_lock' } ),
        html      => $c->render_to_string(
            'sse',
            type      => 'new_lock',
            new_value => undef,
            count     => undef,
            action    => undef,
            index     => undef,
            %{$data}
        ),
    };
    $emitter->emit( sse_log => $msg );
};

########################  ------   ########################

helper 'reply.forbidden' => sub($c) {
    $c->respond_to(
        json => { json     => { error => 'Forbidden' }, status => 403 },
        html => { template => 'forbidden',              status => 403 },
        any  => { text     => 'Forbidden',              status => 403 }
    );
};

helper 'is_fetch' => sub($c) {

    my $headers = $c->req->headers;

#my $site    = $headers->header('Sec-Fetch-Site') // ''; # 'same-origin' || 'same-site' || 'none' - good
    my $dest = $headers->header('Sec-Fetch-Dest')
      // '';    # 'empty' - fetch ; 'document' || 'iframe' - normal load
    my $xhr = $headers->header('X-Requested-With') // '';    # XMLHttpRequest - old style JavaScript

    return ( $dest eq 'empty' || $xhr eq 'XMLHttpRequest' );

    #my $bool = $req->is_xhr;
    #Check X-Requested-With header for XMLHttpRequest value.
};

helper 'cache.one_year' => sub ($c) {
    $c->res->headers->cache_control('private, max-age=31536000, immutable');
};
helper 'cache.no_caching' => sub ($c) {
    $c->res->headers->cache_control('no-store, no-cache, must-revalidate, max-age=0');
    $c->res->headers->header( 'Pragma' => 'no-cache' );
    $c->res->headers->expires(0);
};
helper img_cache => sub { $cache };

#MIME::Base64::URLSafe::encode
#MIME::Base64::URLSafe::decode
helper author_bytes => sub {
    my ( $c, $id ) = @_;
    my @w = unpack 'n8', MIME::Base64::URLSafe::decode($id);
    return (
        $w[1] % 46 + 40,              # sat 40..85
        $w[2] % 36 + 20,              # lgt 30..65
        ( $w[0] * 137.508 ) % 360,    # hue
        $w[3],                        # icon
    );
};

helper author_bytes_old => sub {
    my ( $c, $id ) = @_;

    my $colors = $author_bytes_hash{$id};
    unless ( defined $colors ) {
        $id =~ s/-//g;

        # 4c7e1c 3d9459
        my $n     = hex( substr( $id, 0, 6 ) );
        my $m     = hex( substr( $id, 6, 6 ) );
        my @bytes = (
            ( $n & 0xFFF ) % 40,              # saturation: 30-70
            ( ( $n >> 12 ) & 0xFFF ) % 20,    # light 30-50
            ( $m & 0xFFF ) % 360,             # hue
            $n,                               # icon
        );

        $author_bytes_hash{$id} = \@bytes;
        return @bytes;
    }
    return @$colors;
};

helper thread_icon_bytes => sub {
    my ( $c, $uuid_text ) = @_;

    my $uuid_bytes;

    return ( 0, 0, 0, 0, 0, 0, 0, 0 ) unless ( UUID::parse( $uuid_text, $uuid_bytes ) == 0 );

    my @w = unpack 'n8', $uuid_bytes;

    my @r = (

        #ICON #1
        $w[1] % 46 + 40,              # sat 40..85
        $w[2] % 36 + 20,              # lgt 30..65
        ( $w[0] * 137.508 ) % 360,    # hue
        $w[3],                        # icon

        #ICON #2
        $w[5] % 46 + 40,              # sat 40..85
        $w[6] % 36 + 20,              # lgt 30..65
        ( $w[4] * 137.508 ) % 360,    # hue
        $w[7],                        # icon
    );
    return @r;

};
helper thread_icon_bytes_old => sub {
    my ( $c, $id ) = @_;

    $id =~ s/-//g;
    my @bytes = map { hex($_) } $id =~ /(....)/g;

    # 5e06c6fa-f14a-424b-951a-5fab897df4c0
    # 5e06c6faf14a424b951a5fab897df4c0
    # 5e06 c6fa f14a 424b     951a 5fab 897d f4c0

    my @r = (

        $bytes[0] % 360,    # hue 1
        $bytes[1] % 360,    # hue 2
        $bytes[2] % 360,    # hue 3
        $bytes[3] % 360,    # hue 4
        $bytes[0],          # icon 1
        $bytes[7],          # icon 2
        $bytes[3],          # icon 3
        $bytes[4],          # icon 4
    );
    return @r;

};

helper signed_thread_id => sub {
    my ( $c, $thread_id ) = @_;
    my ($sign) = uuid_to_signed( $c, $thread_id );
    return $sign;
};

helper relative_time => sub {
    my ( $c, $t ) = @_;

    #concise - short time string "20 minutes ago" vs "20m ago"
    return concise( ago( int( ( $c->stash('timestamp') - $t ) / 1000 ), 1 ) );
};

helper iso_time => sub {
    my ( $c, $t ) = @_;
    my $timestamp = strftime "%Y-%m-%dT%H:%M:%SZ", gmtime($t);
    return $timestamp;
};

# not_found.html.ep, stranger.html.ep
helper get_random_uuid => sub {
    my ($c) = @_;
    return uuid();
};

helper gen_author_id => sub {
    my ($c) = @_;

    my $author_id;
    do {
        my $bytes = urandom($author_id_bytes);
        $author_id = MIME::Base64::URLSafe::encode($bytes);
    } while ( $author_id !~ $author_id__re );

    $c->log->debug( 'NEW RANDOM USER ID NEW: ' . $author_id );

    return $author_id;
};

helper gen_author_id_old => sub {
    my ($c) = @_;

    my $author_id = substr( uuid(), 24, 12 );
    $c->log->debug( 'NEW RANDOM USER ID: ' . $author_id );

    #return $c->reply->exception('Wrong aid...') unless $author_id =~ $author_id_re;

    return $author_id;
};

helper token_sign => sub ( $c, $string ) {
    my $secret    = $sign_regular_secret;
    my $signature = Digest::SHA::hmac_sha256_hex( $string, $secret );
    return "$string--$signature";
};
helper token_test => sub ( $c, $token ) {
    my $secrets = $c->app->secrets;

    # Check signature with rotating secrets
    if ( $token =~ s/--([^\-]+)$// ) {
        my $string    = $token;
        my $signature = $1;

        #my $valid;
        my $secret = $sign_regular_secret;
        my $check  = Digest::SHA::hmac_sha256_hex( $string, $secret );
        return $string if Mojo::Util::secure_compare( $signature, $check );

    }
    return;
};

Mojo::IOLoop->recurring(
    $storage_cleanup => sub {
        cleanup_task();
    }
);

# GET / - welcome
# GET /home - chat list
# GET /help - mini help
# GET /about - Terms&Srv
# GET /events - SSE
# GET /j/<thread_id:thread_re> - join chat and redirect
# GET /t/<thread_id:thread_re> - open chat UI
# GET /t/<thread_id:thread_re>/<seq>.webp - chat images
# GET /t/<thread_id:thread_re>/<seq>.webm - chat audio
# GET /t/<thread_id:thread_re>/about - open description dialog|page (links, words,  qr codes, export one chat config)

# POST /t/<thread_id:thread_re>/message - new chat message (nonJS redirect back to CHAT)
# POST /t/<thread_id:thread_re>/react - react on chat message (nonJS redirect back to CHAT)
# POST /t/<thread_id:thread_re>/clear - delete all messages in the chat (full reload - redirect back to CHAT)
# POST /t/<thread_id:thread_re>/lock - lock chat (full reload - redirect back to CHAT)

# [rename, delete, export ]
# POST /t/<thread_id:thread_re>/remove - remove chat (redirect to HOME)
# POST /t/<thread_id:thread_re>/rename - rename chat (redirect to ????)

# POST /home/ - home general actions (POST) [nickname, reset id, panic, import, export all at once]

# POST /report - secret enter
#

## ROUTES

post '/t/<thread_id:thread_re>/<operation>' =>
  [ operation => [qw(clear lock remove rename message react)] ] => sub ($c) {
    if ( $c->validation->csrf_protect->has_error('csrf_token') ) {
        $c->log->error("post_actions: csrf_protect :: has_error");
        return $c->reply->forbidden;
    }

    my $author_id = $c->session('author_id');
    unless ( defined $author_id ) {
        $c->log->debug('post_actions: bad author_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    my $nickname  = $c->session('nickname');
    my $thread_id = $c->param('thread_id');
    my $operation = $c->param('operation');

    if ( $thread_id eq $srv_thread_id ) {
        $c->log->warn('post_actions: POST ACTION ON SRV IDs Forbidden');
        $c->log->error("post_actions: srv_thread");
        return $c->reply->forbidden;
    }

    my $list = $c->session('list') // {};

    unless ( defined $list->{$thread_id} ) {
        $c->log->error('post_actions: bad thread_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    my $url = $c->url_for( 'chat_ui', thread_id => $thread_id );

    if ( $operation eq 'message' ) {    #new message
        $c->log->debug("post_actions: new message to thread $thread_id");
        return post_message($c);
    }
    elsif ( $operation eq 'react' ) {    #react on message (like, dislike etc.)
        $c->log->debug("post_actions: new reaction to thread $thread_id");
        return post_reactions($c);
    }
    elsif ( $operation eq 'clear' ) {    #delete messages
        my $del_rows =
          $c->sqlite->db->query( 'DELETE FROM messages WHERE thread = ?', $thread_id )->rows;
        $c->log->debug("post_actions: Clear all messages for $thread_id; rows: $del_rows");
        $c->event->new_clear(
            {
                thread_id => $thread_id,
                author_id => $author_id,
                nickname  => $nickname,
                epoch     => time_ms(),
            }
        ) unless $del_rows == 0;
    }
    elsif ( $operation eq 'lock' ) {    #lock, make impossible to add new mssages
        $c->sqlite->db->query( 'UPDATE threads SET lck = 1 WHERE thread = ?', $thread_id );
        $c->log->debug("post_actions: Lock for new messages for $thread_id");
        $c->event->new_lock(
            {
                thread_id => $thread_id,
                author_id => $author_id,
                nickname  => $nickname,
                epoch     => time_ms(),
            }
        );
    }
    elsif ( $operation eq 'remove' ) {    #remove chat from list
        $c->log->debug( 'post_actions: REMOVE ' . $thread_id );
        delete $list->{$thread_id};
        $url = $c->url_for('get_home');
    }
    elsif ( $operation eq 'rename' ) {
        my $new_name = $c->param('chat-name') // '';
        $new_name =~ s/[&<>"']//g;
        $new_name = substr( $new_name, 0, $rename_length );
        if ( length($new_name) > 0 ) {
            $list->{$thread_id}->{'name'} = $new_name;
            $c->log->debug( 'CHAT RENAME: thread_id ' . $thread_id . ' to  new_name ' . $new_name );
        }
        $url = $c->url_for('get_home');
    }
    else {
        $c->log->error('post_actions: UNKNOWN ACTION');

        #$c->log->error($c->req->to_string);
        return $c->reply->not_found;
    }

    $c->redirect_to($url);
  } => 'post_actions';

# one-time enter to set thread (ONLY); author_id reuse or gen NEW
# share link or copy-paste REquestID from about page
# signature test only here
# join new chat
get '/j/<thread_id:thread_re>' => sub ($c) {

    $c->log->debug('JOIN CHAT START');

    #$c->app->log->debug($c->dumper($c->session));
    my $thread_id = $c->param('thread_id');
    my $sign      = $c->param('s');

    # bot preview BEGIN
    my $ua     = lc( $c->req->headers->user_agent // '' );
    my $is_bot = $ua =~ /bot|facebookexternalhit/;           #already in LOW case
    if ($is_bot) {
        my $url = $c->req->url->to_abs;

        $c->log->debug( 'root_half_set GOTO BOT CARD >>>>>>>>>>>>>>, user-agent: ' . $ua );
        return $c->render(
            template      => 'bot_preview',
            status        => 200,
            layout        => undef,
            title         => $title,
            thread_id_cut => substr( $thread_id, 0, 3 ),

            #description => 'Shared link',
            #image_url   => $img,
            page_url => $url,
        );
    }

    # bot preview END

    #sig in HEX 34 char long (17 bytes)
    if ( defined $sign && $sign =~ /^[a-f0-9]{34}$/ ) {

        #test for regular signature (no req thread to be empty
        if ( uuid_signed_test( $c, $thread_id, $sign ) ) {
            $c->log->info("get_join: good regular signature");
        }
        elsif ( uuid_signed_test( $c, $thread_id, $sign, $sign_restricted_secret ) ) {
            $c->log->info("get_join: good restricted signature, check thread to be empty");
            if ( test_thread_id_is_used( $c, $thread_id ) ) {
                $c->log->error("get_join: good restricted signature but thread already in use");
                return $c->reply->not_found;
            }
        }
        else {
            $c->log->error("get_join: test signature failed");
            return $c->reply->not_found;
        }

        #if failed test for stranger|empty thread signature

    }
    else {
        $c->log->error("get_join: wrong signature or absent");
        return $c->reply->not_found;
    }

    my $author_id = $c->session('author_id');

    unless ( defined $author_id ) {
        $author_id = $c->gen_author_id();

        #my $thread_id_short = thread_id_short($thread_id);
        #save to session
        $c->session( author_id => $author_id );
    }

    #NEW WAY (skip name from URL, bad idea!)
    my $list = $c->session('list') // {};

    unless ( defined $list->{$thread_id} || $thread_id eq $srv_thread_id ) {
        $list->{$thread_id} = { seq => -1, ts => time_ms(), name => thread_id_short($thread_id) };
        $c->session( 'list', $list );
    }

    $c->log->debug('JOIN THREAD PATH - GOT TO CHAT UI =====');
    $c->log->debug("thread_id: $thread_id");
    $c->log->debug("author_id: $author_id");

    my $url = $c->url_for( 'chat_ui', thread_id => $thread_id );
    $c->redirect_to($url);

} => 'get_join';

# get chat images
get '/t/<thread_id:thread_re>/<seq_id:seq_id_re>.webp' => sub ($c) {

    #warn $c->req->to_string;

    unless ( defined $c->session('author_id') ) {
        $c->log->debug('IMG - GET - bad author_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    my $seq_id    = $c->param('seq_id');
    my $thread_id = $c->param('thread_id');

    my $list = $c->session('list') // {};
    if ( defined $list->{$thread_id} ) {

        my $image_cached_key = "$thread_id-$seq_id-image";

        #TEST eTAG
        #my $req_etag = $c->req->headers->if_none_match // 'no-etag';
        if (   $c->req->headers->if_none_match
            && $c->req->headers->if_none_match eq $image_cached_key )
        {
            $c->log->debug("MEDIA NOT CHANGED (304) '$image_cached_key'");
            return $c->rendered(304);
        }

        my $image_bytes = $c->img_cache->get($image_cached_key);

        if ( !$image_bytes ) {
            my $message = $c->sqlite->db->query(
'SELECT m.media, m.epoch FROM messages m WHERE m.media is not NULL AND m.thread = ? AND m.seq = CAST(? AS INTEGER)',
                $thread_id, $seq_id
            )->hash;
            $image_bytes = $message->{media};

            $c->img_cache->set( $image_cached_key => $image_bytes );
            $c->log->debug("MEDIA FROM SQL by '$image_cached_key'");
        }
        else {
            $c->log->debug("MEDIA FROM CACHE by '$image_cached_key'");
        }

        #1y cache life
        $c->cache->one_year;

        #$c->res->headers->last_modified(Mojo::Date->new($last_modified));
        #$c->res->headers->last_modified($last_modified);
        $c->res->headers->content_type('image/webp');
        $c->res->headers->etag($image_cached_key);

        return $c->render( data => $image_bytes, format => 'webp' );
    }
    else {
        return $c->render( data => '', status => 404 );
    }

    #$c->render(data => $out_data, format => 'webp');
} => 'get_media_image';

#get chat audio
get '/t/<thread_id:thread_re>/<seq_id:seq_id_re>.webm' => sub ($c) {

    #warn $c->req->to_string;

    unless ( defined $c->session('author_id') ) {
        $c->log->debug('AUDIO - GET - bad author_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    my $seq_id    = $c->param('seq_id');
    my $thread_id = $c->param('thread_id');

    my $list = $c->session('list') // {};
    if ( defined $list->{$thread_id} ) {

        my $media_cached_key = "$thread_id-$seq_id-audio";

        if (   $c->req->headers->if_none_match
            && $c->req->headers->if_none_match eq $media_cached_key )
        {
            $c->log->debug("MEDIA NOT CHANGED (304) '$media_cached_key'");
            return $c->rendered(304);
        }

        my $media_bytes = $c->img_cache->get($media_cached_key);

        if ( !$media_bytes ) {
            my $message = $c->sqlite->db->query(
'SELECT m.media FROM messages m WHERE m.media is not NULL AND m.thread = ? AND m.seq = CAST(? AS INTEGER)',
                $thread_id, $seq_id
            )->hash;
            $media_bytes = $message->{media};
            $c->img_cache->set( $media_cached_key => $media_bytes );
            $c->log->debug("MEDIA FROM SQL by '$media_cached_key'");
        }
        else {
            $c->log->debug("MEDIA FROM CACHE by '$media_cached_key'");
        }

#my $message = $c->sqlite->db->query('SELECT m.media FROM messages m WHERE m.media is not NULL AND m.thread = ? AND m.seq = CAST(? AS INTEGER)', $thread_id, $seq_id)->hash;
#1y cache life
        $c->cache->one_year;

        my $asset = Mojo::Asset::Memory->new->add_chunk($media_bytes);
        $c->res->headers->content_type('audio/webm');
        $c->res->headers->etag($media_cached_key);
        return $c->reply->asset($asset);

        #return $c->render(data => $media_bytes, format => 'webm');
    }
    else {
        return $c->render( data => '', status => 404 );
    }

    #$c->render(data => $out_data, format => 'webp');
} => 'get_media_audio';

# main enter
# CHAT UI
get '/t/<thread_id:thread_re>' => sub ($c) {

    # test headers for sign of FETCH() request: layout
    my $is_fetch = $c->is_fetch();

    #$c->log->debug('root_short START');
    #$c->log->debug($c->dumper($c->session));

    my $author_id = $c->session('author_id');
    my $thread_id = $c->param('thread_id');

    #my $thread_id_list = $c->session('thread_id_list') // {};
    my $list = $c->session('list') // {};

    if ( defined $author_id && $thread_id eq $srv_thread_id ) {
        $c->log->debug('chat_ui: GOTO SERVICE BOARD ===========');

        return board( $c, $thread_id, $srv_title, 0, $author_id );

    }
    elsif ( defined $author_id && defined $list->{$thread_id} ) {

        #warn $c->req->to_string;
        $c->log->debug('chat_ui: BOARD with SEQ nad NAME ===========');
        my $thread_name = $list->{$thread_id}->{name};
        my $thread_seq  = $list->{$thread_id}->{seq};

        return board( $c, $thread_id, $thread_name, $thread_seq, $author_id );
    }
    else {
        #warn $c->req->to_string;
        $c->log->debug('chat_ui: bad thread_id list and or author_id - GOTO 404 >>>>>>>>>>>>>>');

        return $c->reply->not_found;
    }

    #$c->log->debug('root_short END');
    #$c->log->debug($c->dumper($c->session));
} => 'chat_ui';

#no access without auth
get '/help' => sub ($c) {
    my $author_id = $c->session('author_id');

    if ( defined $author_id ) {
        my $is_fetch = $c->is_fetch();
        $c->render( layout => $is_fetch ? undef : 'minimal', template => 'help', home => 'Help' );
    }
    else {
        $c->log->debug('HELP - bad  author_id - GOTO 404 >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

} => 'get_help';

#access without AUTH
get '/tos' => sub ($c) {
    $c->render( template => 'about', error => '', random_uuid => '' );
} => 'get_tos';

post '/home' => sub ($c) {

    #warn "HOME :: POST";
    #warn $c->req->to_string;

    if ( $c->validation->csrf_protect->has_error('csrf_token') ) {
        $c->log->error("HOME :: POST :: csrf_protect :: has_error");
        return $c->reply->forbidden;
    }

    my $author_id = $c->session('author_id');

    unless ( defined $author_id ) {
        $c->log->debug('HOME - bad author_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    if ( defined $c->param('reset-id') ) {

        $c->log->debug('RESET AUTHOR_ID REQUESTED  =========');
        my $author_id = $c->gen_author_id();
        $c->session( 'author_id' => $author_id );
        $c->session( 'nickname'  => undef );
        my $url = $c->url_for('get_home');
        return $c->redirect_to($url);

    }
    elsif ( defined $c->param('reset-all') ) {

        $c->log->debug('RESET ALL REQUESTED =========');
        $c->session( expires => 1 );

        #purge_all_cookies($c);
        #$c->res->headers->header( 'Clear-Site-Data' => '"cookies", "storage"' );

        my $url = $c->url_for('root_bare');
        return $c->redirect_to($url);

    }
    elsif ( defined $c->param('save-nickname') ) {

        #warn $c->req->to_string;

        my $nickname = $c->param('nickname');
        if ( defined $nickname ) {

            #sanitize and cut to length limit
            $nickname =~ s/[&<>"'\r\n]//g;
            $nickname = substr( $nickname, 0, $rename_length );

            if ( length $nickname > 0 ) {
                $c->log->debug( 'SET nickname to ' . $nickname );
                $c->session( 'nickname' => $nickname );
            }
            else {
                $c->log->debug('SET nickname to UNDEF');
                $c->session( 'nickname' => undef );
            }

        }
        else {
            return $c->reply->exception('');
        }

        my $url = $c->url_for('get_home');
        return $c->redirect_to($url);

    }
    elsif ( defined $c->param('random-chat') ) {

        # gen random UUID
        # check non exists in THREADS table
        # sign
        # redirect to HALF_SET

        my $random_thread_id = uuid();

        my ( $sing_hex, $uuid_bytes, $sign_bytes ) =
          uuid_to_signed( $c, $random_thread_id, $sign_restricted_secret )
          ;    # $sign_restricted_secret turnd thread unuded test
        my $url =
          $c->url_for( 'get_join', thread_id => $random_thread_id )->query( 's' => $sing_hex );
        return $c->redirect_to($url);

    }
    elsif ( defined $c->param('service-chat') ) {

        my $url = $c->url_for( 'chat_ui', thread_id => $srv_thread_id );
        return $c->redirect_to($url);

    }
    elsif ( defined $c->param('import') ) {

        #import as URL
        #import as author ID (signed)
        #import as word list

        my $data = $c->param('import') // '';
        $data =~ s/^\R+|\R+$//g;
        $c->log->debug( 'IMPORT: >>' . $data . '<<' );

        #url with sign (copy&paste bare join url
        if ( $data =~
            /([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\?s=([0-9a-f]+)/i )
        {
            my $thread_id      = $1;
            my $thread_id_sign = $2;
            my $url =
              $c->url_for( 'get_join', thread_id => $thread_id )->query( 's' => $thread_id_sign );
            $c->log->debug( 'IMPORT by URL: ' . $url );
            return $c->redirect_to($url);
        }
        elsif ( $data =~ $author_id_signed__re ) {
            my $author_id = $c->token_test($data);
            if ( defined $author_id ) {
                $c->log->debug( 'IMPORT AUTHOR ID: ' . $author_id );
                $c->session( author_id  => $author_id );
                $c->session( 'nickname' => undef );
                $c->flash( message => 'Success!', data => '' );
                my $url = $c->url_for('get_home');
                return $c->redirect_to($url);
            }
            else {
                $c->log->debug('IMPORT AUTHOR ID: token_test FAILED');
            }
        }
        else {
            $c->log->debug('IMPORT WORD LIST');
            my ( $thread_id, $thread_id_sign ) = parce_words_input( $c, $data );

            #if decode success - redirect to HALF_SET
            if ( defined $thread_id && defined $thread_id_sign ) {
                my $url = $c->url_for( 'get_join', thread_id => $thread_id )
                  ->query( 's' => $thread_id_sign );
                return $c->redirect_to($url);
            }
        }
        $c->log->warn('IMPORT FAILED');
        $c->flash( message => 'Failed!', data => $data );
        my $url = $c->url_for('get_home');
        $c->redirect_to($url);

    }
    elsif ( defined $c->param('export-all') ) {
        my $list = $c->session('list') // {};
        return export_all( $c, $author_id, $list );
    }
    elsif ( defined $c->param('wordlist') ) {

        #return $c->reply->not_found;
        return $c->render(
            json   => { wordlist => \@bip39words },
            status => 200
        );
    }
    else {
        $c->log->error('home_actions: UNKNOWN ACTION');

        #$c->log->error($c->req->to_string);
        return $c->reply->not_found;
    }

    my $url = $c->url_for('get_home');
    $c->redirect_to($url);

} => 'post_home';

get '/home' => sub ($c) {

    $c->log->debug('home START');

    #$c->log->debug($c->dumper($c->session));

    my $is_fetch = $c->is_fetch();

    my $author_id = $c->session('author_id');
    my $nickname  = $c->session('nickname');

    unless ($author_id) {
        $c->log->debug('HOME - bad author_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    $c->stash( author_id => $author_id );
    $c->stash( nickname  => $nickname );
    my $list = $c->session('list') // {};

    my $f = $c->param('t_id');    #HomeConnector.js fetchOneChat(threadId)

    my @filter = keys %$list;

    if ($f) {
        @filter = grep { $_ eq $f && defined( $list->{$_} ) } @filter;
    }

    my @thread_list =
      map { { thread_id => $_, %{ $list->{$_} } } } grep { $_ ne $srv_thread_id } @filter;

    if (@thread_list) {
        my @query_thread_id_list = map { $_->{thread_id} } @thread_list;

        #$c->log->warn('@filter',app->dumper(@filter));
        #$c->log->warn('@thread_list',app->dumper(@thread_list));
        #$c->log->warn('@query_thread_id_list',app->dumper(@query_thread_id_list));
        my $query_ph = join( ',', ('?') x @query_thread_id_list );

        my $sql_stat = <<SQL;
SELECT
    thread as thread_id,
    max(seq) as max_seq,
    epoch,
    content,
    author_id,
    nickname,
    media_type,
    case when media is null then false else true end as has_media
FROM messages m
WHERE thread in ($query_ph)
group by thread
SQL

        #$c->log->debug($c->dumper($sql_stat));

        my $stat = $c->sqlite->db->query( $sql_stat, @query_thread_id_list )->hashes;

        #$c->log->debug($c->dumper($stat));
        my %stat = map { $_->{thread_id} => \%{$_} } @$stat;

        #$c->log->debug($c->dumper(\%stat));

        #rewrite 'ts' of LIST with epoch from STAT for LIST sorting
        #use epoch inside STAT for AGO time
        for my $lst (@thread_list) {
            my $tmp = $stat{ $lst->{thread_id} };
            if ( defined $tmp ) {
                delete $tmp->{thread_id};
                $lst->{stat} = $tmp;
                $lst->{ts}   = $tmp->{epoch};
                $lst->{badge} =
                    $lst->{seq} >= 0
                  ? $lst->{stat}->{max_seq} - $lst->{seq}
                  : $lst->{stat}->{max_seq} + 1
                  ; # if $lst->{seq} == -1 then seq from SQL is last id, last id + 1 = unread number
                $lst->{unread} = $lst->{stat}->{max_seq} > $lst->{seq} ? 1 : 0;
            }
            else {
                $lst->{stat}   = {};
                $lst->{badge}  = 0;
                $lst->{unread} = 0;
            }

#$lst->{badge} = defined($lst->{stat}->{max_seq}) ? abs(($lst->{last_seq} // 0) - ($lst->{stat}->{max_seq} // 0)) : 0;
        }

        #$c->log->debug($c->dumper(@thread_list));

    }

    my @sorted_list = sort { $b->{ts} <=> $a->{ts} } @thread_list;

    #$c->log->debug($c->dumper(@sorted_list));

    if ($is_fetch) {
        if ( defined $c->param('refresh') ) {
            my $has_new = grep { $_->{unread} > 0 } @sorted_list;
            return $c->rendered(204) unless $has_new;
        }
        $c->render( template => 'home_history', history => \@sorted_list );
    }
    else {
        $c->render( template => 'home', history => \@sorted_list );
    }

} => 'get_home';

#export certain chat
get '/t/<thread_id:thread_re>/about' => sub ($c) {

    use SVG::Barcode::QRCode;
    $c->log->debug('home export START');

    #$c->log->debug($c->dumper($c->session));

    my $thread_id = $c->param('thread_id');
    my $author_id = $c->session('author_id');

    unless ($author_id) {
        $c->log->debug('HOME - bad author_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    my $list = $c->session('list') // {};

    unless ( defined $list->{$thread_id} ) {
        $c->log->debug('HOME - short id - GOTO DIE >>>>>>>>>>>>>>');
        return $c->reply->exception('');

        #return(1/0)
    }

    my $name = $list->{$thread_id}->{'name'};
    my ( $sing_hex, $uuid_bytes, $sign_bytes ) = uuid_to_signed( $c, $thread_id );

    my $type = $c->param('type');

    my $is_fetch = $c->is_fetch();

    my %params = (
        level  => 'M',
        margin => 2,
        class  => 'qrcode'
    );
    my $qrcode = SVG::Barcode::QRCode->new(%params);

    #my $svg_code = $qrcode->plot('https://perldoc.pl');

    #$c->render(layout => 'minimal', template => 'help', home => 'Help');
    my ( $phrases_hex, $phrases_words ) = uuid_to_words( $uuid_bytes . $sign_bytes );
    $c->respond_to(
        json => {
            json => {
                thread_id     => $thread_id,
                sign          => $sing_hex,
                name          => $name,
                phrases_hex   => $phrases_hex,
                phrases_words => $phrases_words
            }
        },
        html => {
            layout        => $is_fetch ? undef : 'minimal',
            home          => 'Export',
            template      => 'export',
            name          => $name,
            thread_id     => $thread_id,
            sign          => $sing_hex,
            phrases_hex   => $phrases_hex,
            phrases_words => $phrases_words,
            qrcode        => $qrcode
        },
        any => { text => 'Unsupported format', status => 415 }
    );

    #}

} => 'get_about';

# stranger post form (signed uuid input)
post '/report' => sub ($c) {

    $c->log->debug('BARE ROOT - INVITE');

    # REPORT NOT FOR VALID USERS !!! How did he get here??
    if ( defined $c->session('author_id') ) {
        $c->log->error('BARE ROOT - HAS AUTHOR ID AND GOT INVITE????? ');

        #return $c->reply->exception('');
        my $url = $c->url_for('get_home');
        return $c->redirect_to($url);

    }

    #warn $c->req->to_string;

    # $from should be EMPTY?????

    my $from    = $c->param('from')    // '';
    my $message = $c->param('message') // '';

    if ( $message =~ /\r\n/ ) {
        $c->log->debug("POST: \\r\\n symbols!!!! Do normalize");
        $message =~ s/\r\n/\n/g;

    }

    my $secret = 1;
    if ( length($stranger_password) > 0 ) {
        $secret = Mojo::Util::secure_compare( $from, $stranger_password );
    }

    my ( $thread_id, $thread_id_sign ) =
      $secret ? parce_words_input( $c, $message ) : ( undef, undef );

    #if decode success - redirect to HALF_SET
    if ( defined $thread_id && defined $thread_id_sign ) {

        # depending on $thread_id_sign size:
        # if SIGN is 12 char long - normal sign - proceed
        # if SIGN is 34 char long - stranger welcome page - TEST thread_id is NOT busy

        my $url =
          $c->url_for( 'get_join', thread_id => $thread_id )->query( 's' => $thread_id_sign );
        $c->log->debug(
            "root_report: thread_id $thread_id, thread_id_sign: $thread_id_sign, redirect to $url");
        return $c->redirect_to($url);

    }
    else {
        $c->log->warn("root_report: parsing message failed");
    }

    #decode failed - show form again (silence)
    $c->flash( message => 'Your form was submitted successfully!' );
    my $url = $c->url_for('root_bare');    #->query(next => '');
    return $c->redirect_to($url);

    #$c->render(template => 'stranger', status => 429); #429 - Too Many Requests
    #$c->reply->not_found;
    #return;

} => 'root_report';

post '/welcome' => sub ($c) {

    $c->log->debug('Welcom form enter');

    # REPORT NOT FOR VALID USERS !!! How did he get here??
    if ( defined $c->session('author_id') ) {
        $c->log->error('post_welcome: HAS AUTHOR ID AND GOT to WELCOME????? ');

        #return $c->reply->exception('');
        my $url = $c->url_for('get_home');
        return $c->redirect_to($url);
    }

    #warn $c->req->to_string;
    my $secret_unsafe = $c->param('secret') // '';
    my $config_unsafe = $c->param('config') // '';

    my $default_return_url = $c->url_for('root_bare');
    $c->log->debug( 'post_welcome: default_return_url ' . $default_return_url );

    # rate limit
    my $window_sec = 20;
    my $epoch      = time();
    my $timestamp  = $epoch - ( $epoch % $window_sec );
    my $limiter    = $welcome_rate_limit_last_ts == $timestamp;

    if ($limiter) {
        $c->log->error( 'post_welcome: limiter =>=>=>=>=>=>=>=>=>', $timestamp );
        $c->flash( message => 'Too Many Requests', data => $config_unsafe );

        $c->render_later;
        Mojo::IOLoop->timer(
            2 => sub {
                return $c->redirect_to($default_return_url);
            }
        );
        return;

    }

    #set current TS for next request
    $welcome_rate_limit_last_ts = $timestamp;

    my $valid;

    # one or more secret word/phrases are available in $welcome_secrets
    for my $scrt (@$welcome_secrets) {

        #       rewrite to bcrypt_check() instead of plain text
        #       my $check = Digest::SHA::hmac_sha256_hex($user_input, $secret);
        #       ++$valid and last if Mojo::Util::secure_compare($welcome_hmac, $check);
        ++$valid and last if Mojo::Util::secure_compare( $scrt, $secret_unsafe );
    }

    unless ($valid) {
        $c->log->error('post_welcome: WRONG SECRET');
        $c->flash( message => 'Something wrong', data => $config_unsafe );

        #my $url = $c->url_for('root_bare');
        return $c->redirect_to($default_return_url);
    }

    if ( length($config_unsafe) > 4 ) {
        if ( $config_unsafe =~ /\r\n/ ) {
            $c->log->debug("POST: \\r\\n symbols!!!! Do normalize");
            $config_unsafe =~ s/\r\n/\n/g;
        }

        if ( $config_unsafe =~ $author_id_signed__re ) {
            if ( my $author_id = $c->token_test($config_unsafe) ) {
                $c->log->debug( 'IMPORT AUTHOR ID: ' . $author_id );
                $c->session( author_id  => $author_id );
                $c->session( 'nickname' => undef );
                my $url = $c->url_for('get_home');
                return $c->redirect_to($url);
            }
            else {
                $c->log->debug('IMPORT AUTHOR ID: token_test FAILED');
            }
        }
        elsif ( my ( $thread_id, $thread_id_sign ) = parce_words_input( $c, $config_unsafe ) ) {
            my $url =
              $c->url_for( 'get_join', thread_id => $thread_id )->query( 's' => $thread_id_sign );
            return $c->redirect_to($url);
        }
        else {
            # has config byt decode failed - show form again ()
            $c->log->warn("post_welcome: parsing config failed");
            $c->flash( message => 'Your config is wrong', data => $config_unsafe );
            return $c->redirect_to($default_return_url);
        }
    }
    else {
        my $random_thread_id = uuid();
        my ( $sing_hex, $uuid_bytes, $sign_bytes ) =
          uuid_to_signed( $c, $random_thread_id, $sign_restricted_secret )
          ;    # $sign_restricted_secret turns thread emptiness check
        my $url =
          $c->url_for( 'get_join', thread_id => $random_thread_id )->query( 's' => $sing_hex );
        return $c->redirect_to($url);
    }

} => 'post_welcome';

# stranger cold enter
get '/' => sub ($c) {

    if (defined $c->session('author_id')) {
        $c->log->debug('BARE ROOT - REDIRECT TO HOME =============');
        my $url = $c->url_for('get_home');
        return $c->redirect_to($url);
    }
    else {
        $c->log->debug('BARE ROOT - SHOW STRANGER PAGE >>>>>>>>>>>>>>');

        return $c->render(template => 'welcome_open');

    }

} => 'root_bare';

get '/die' => sub ($c) {
    return ( 1 / 0 );
    return $c->reply->exception('Wrong aid...');
};

#get '/home/events/<thread_id:thread_re>' => { thread_id => $srv_thread_id } => sub ($c) {
get '/events/<thread_id:thread_re>' => { thread_id => $srv_thread_id } => sub ($c) {

    #warn $c->req->to_string;

    my $check_nginx_sse_proxied = $c->req->headers->header('X-SSE-Proxied') // '';
    if ( length($check_nginx_sse_proxied) == 0 ) {
        $c->log->debug('ENT - X-SSE-Proxied header NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->exception('CONFIG_ERROR');
    }

    $c->log->debug("ENT - X-SSE-Proxied header: '$check_nginx_sse_proxied'");

    my $author_id = $c->session('author_id');
    my $thread_id = $c->param('thread_id');
    my $list      = $c->session('list') // {};

    #reject on absent of author_id
    unless ( defined $author_id ) {
        $c->log->debug('ENT - GET - bad author_id  or thread_idx- RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    #my $thread_id_list = $c->session('thread_id_list') // {};

    my $sub_count = keys %$list;

    #stop reconnect on empty thread_id_list
    if ( $sub_count == 0 ) {
        $c->log->debug('EVT - GET - empty thread_list - >>>>>>>>>>>>>>');

        #return $c->rendered(204);
    }

    #test correctness of optional $thread_id (srv is fallback default value)
    if ( $thread_id ne $srv_thread_id ) {
        unless ( defined $list->{$thread_id} ) {
            $c->log->debug('EVT - GET - non existent thread_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
            return $c->reply->not_found;
        }
    }

    $c->event->new_join(
        {
            thread_id => $thread_id,
            author_id => $author_id,
            nickname  => $c->session('nickname'),
            epoch     => time_ms(),
        }
    ) if defined $thread_id && $sub_count > 0;

    $c->res->headers->header( 'X-Accel-Buffering' => 'no' );

    # SSE HELPER (type -> event, text -> data
    $c->write_sse;
    $c->write_sse( { comment => ":CONNECTED" } );

    $c->write_sse( { text => '{"empty":"true"}' } ) if $sub_count == 0;

    $c->cache->no_caching;
    $c->res->headers->content_type('text/event-stream');
    $c->res->headers->header( 'Connection'        => 'keep-alive' );
    $c->res->headers->header( 'X-Accel-Buffering' => 'no' );
    $c->inactivity_timeout(3600);
    $c->write_sse;

    #UI expect ping not far then every 30 sec
    my $timer_id = Mojo::IOLoop->recurring(
        20 => sub {

            #$c->write(": ping\n\n");
            $c->write_sse( { type => 'ping', text => '{"ping":20}' } );
        }
    );
    app->log->debug("Client connected, timer $timer_id");

    my $listener_log = sub ( $e, $msg ) {

        #$c->log->warn("SSE_LOG DUMP for $author_id ",app->dumper($msg));
        return unless exists $list->{ $msg->{thread_id} } && $msg->{author_id} ne $author_id;

        #my %data = %{$msg};
        #my $html = delete $data{htmlFragment};
        #my $json = encode_json(\%data);
        $c->write_sse( { type => 'log',  text => $msg->{json} } );
        $c->write_sse( { type => 'html', text => $msg->{html} } )
          if defined $thread_id && $msg->{thread_id} eq $thread_id && defined $msg->{html};

#$c->write("event: emoji\ndata: $json\n\n");
#$c->write_sse({type => 'log', text => qq|<svg height="20px" viewBox="0 -960 960 960" width="20px" fill="CurrentColor"><path d="M552-96H408v-144H144l153-240h-57l240-384 240 384h-57l153 240H552v144Z"/></svg>| });
    };

    $emitter->on( sse_log => $listener_log ) unless $sub_count == 0;

    $c->on(
        finish => sub {
            app->log->debug("Client disconnected, removing timer $timer_id");
            Mojo::IOLoop->remove($timer_id);
            $emitter->unsubscribe( sse_log => $listener_log );

        }
    );
} => 'get_events';

app->start;

#======= SUBS ROUTES ========
#new message POST
sub post_message($c) {

    #warn $c->req->to_string;
    #sleep 10;

    my $is_fetch  = $c->is_fetch();
    my $author_id = $c->session('author_id');
    my $nickname  = $c->session('nickname');

    if ( $c->validation->csrf_protect->has_error('csrf_token') ) {
        $c->log->error("post_message: csrf_protect :: has_error");
        return $c->reply->forbidden;
    }

    unless ( defined $author_id ) {
        $c->log->debug('post_message: bad author_id - RETURN NOT FOUND >>>>>>>>>>>>>>');
        return $c->reply->not_found;
    }

    my $thread_id = $c->param('thread_id');

    #warn $c->req->to_string;

    my $blob;
    my $blob_type = 0;

    #warn $c->dumper($c->session('list'));

    if ( $thread_id eq $srv_thread_id ) {
        $c->log->info("post_message: New message to SRV chat. is it OK?");
    }
    else {
        my $list = $c->session('list') // {};

        unless ( defined $list->{$thread_id} ) {
            $c->log->warn('post_message: POST FAILED, wrong IDs ');
            return $c->reply->exception('wrong ID');
        }
    }

    #warn $c->req->headers->content_type;
    #got IMAGE
    if ( $c->req->headers->content_type =~ /multipart/ ) {

        #warn $c->req->to_string;
        #warn "MULTIPART DATA >>>>";

        if ( $thread_id eq $srv_thread_id ) {
            $c->log->info("post_message: Multipart data skip for SRV");
            goto SKIP_MULTIPART;
        }

        my $audio = $c->req->upload('audio');
        if ($audio) {
            my $size       = $audio->size;
            my $filename   = $audio->filename;
            my ($filetype) = $filename =~ /\.(webm|mp4)$/;
            $c->log->debug( 'post_message: AUDIO size: '
                  . $size
                  . ' PATH: '
                  . $filename
                  . ' TYPE '
                  . $filetype );

            if ( $audio->size > $audio_size ) {
                $c->log->error(
                    "post_message: Audio too big " . $audio->size . ' vs limit ' . $audio_size );
                goto SKIP_MULTIPART;
            }
            unless ( defined $filetype ) {
                $c->log->error("post_message: Audio type not known");
                goto SKIP_MULTIPART;
            }

            my $webm_bytes = webm( $filetype, $audio->slurp );

            unless ( defined $webm_bytes ) {
                $c->log->error("post_message: Audio conversion failed");
                goto SKIP_MULTIPART;
            }
            $blob = $webm_bytes;

            #audio blob type
            $blob_type = 2;

            #temporary hack - skip image processing
            goto SKIP_MULTIPART;

        }

        my $upload = $c->req->upload('image');
        unless ($upload) {
            $c->log->error("post_message: Multipart data read error");
            goto SKIP_MULTIPART;
        }

        $c->log->debug(
            "post_message: Multipart data: " . $upload->filename . "; SIZE: " . $upload->size );

        if ( $upload->size > $image_size ) {
            $c->log->error(
                "post_message: Imager too big " . $upload->size . ' vs limit ' . $image_size );
            goto SKIP_MULTIPART;
        }

        #warn "MULTIPART DATA <<<<<";
        my $img = Imager->new;

        #this size unpredictably bigger then jpeg, don't know how to calc it
        #set file limit instead
        #$img->set_file_limits(reset=>1, bytes=>10_000_000);

        my $r = $img->read( data => $upload->slurp );
        unless ($r) {
            $c->log->error( "post_message: Imager read error" . $img->errstr() );
            goto SKIP_MULTIPART;
        }

        if ( my $orientation = $img->tags( name => 'exif_orientation' ) ) {
            $c->log->debug("post_message: ORIENTATION: $orientation");
            if ( $orientation == 3 ) {
                $img = $img->rotate( right => 180 );
            }
            elsif ( $orientation == 6 ) {
                $img = $img->rotate( right => 90 );
            }
            elsif ( $orientation == 8 ) {
                $img = $img->rotate( right => 270 );
            }
        }

        my $scaled =
          ( $img->getwidth > $image_scale_px || $img->getheight > $image_scale_px )
          ? $img->scale(
            xpixels => $image_scale_px,
            ypixels => $image_scale_px,
            type    => 'min',
            qtype   => 'mixing'
          )
          : $img;

        unless ($scaled) {
            $c->log->error( "post_message: Imager scale error" . $img->errstr() );
            goto SKIP_MULTIPART;
        }

        #my $scaled = $img->scale(xpixels => 400, ypixels => 800, type => 'min', qtype => 'mixing');

        #my $out_data;
        my $s = $scaled->write( data => \$blob, type => 'webp' );
        unless ($s) {
            $c->log->error( "post_message: Imager write error" . $scaled->errstr() );
            $blob = undef;
            goto SKIP_MULTIPART;
        }

        #image blob type
        $blob_type = 1;

    }
  SKIP_MULTIPART:

    #$c->req->headers->content_type eq 'application/x-www-form-urlencoded' VS 'multipart/form-data'

    #TODO: Do NOT allow BLOB+TEXT !!!

    my $reply_to = $c->param('reply-to') // '';

    my $content = $c->param('content') // '';

    if ( $content =~ /\r\n/ ) {
        $c->log->debug("post_message: \\r\\n symbols!!!! Do normalize");
        $content =~ s/\r\n/\n/g;
    }

    if ( length($content) > $msg_length ) {
        $c->log->warn('post_message: MESSAGE LIMET EXCIDED. Truncate.');

#return $c->reply->exception( $c->app->mode eq 'production' ? "FORM DATA 1" :  "FORM MANIPULATION - MSG LENGTH > LIMIT ".length($content)." > $msg_length: $content");
    }
    $content = substr( $content, 0, $msg_length );

    #if contains URL ONLY - keep original
    #if URL mixed with text - SANITIZE
    if ( $content =~ $url_validator ) {
        $c->log->info("post_message: Fount safe URL: $content");
    }
    else {
        #trim new odd lines
        $content =~ s/^\R+|\R+$//g;

        # Sanitize https:// domains: https://example.com → example[.]com
        $content =~ s/(https?:\/\/)([\w.-]+)/'link:\/\/'.$2 =~ s|\.|[.]|gr/giex;
    }

    my ($reply_to_id) = $reply_to =~ /(\d+)/;

    my $new_msg_seq;
    if ( ( length($content) > 0 || defined($blob) ) && $thread_id && $author_id ) {
        my $user_agent     = $c->req->headers->user_agent // 'empty user-agent';
        my $remote_address = $c->tx->remote_address       // 'empty remote-address';
        my $device         = "$remote_address; $user_agent";

        #uuid TEXT, author_id TEXT, text TEXT, epoch INTEGER

        $new_msg_seq = new_message(
            $c,      $thread_id, $author_id, $content, $reply_to_id,
            $device, $blob,      $blob_type, $nickname
        );

    }
    else {
        $c->log->warn("post_message: SKIP TEXT");

        #warn $c->req->to_string;
    }

    #FETCH RETURN - CODE
    if ($is_fetch) {
        return $c->rendered( defined($new_msg_seq) ? 201 : 403 );
    }
    else {
        my $url = $c->url_for( 'chat_ui', thread_id => $thread_id );
        return defined($new_msg_seq) ? $c->redirect_to($url) : $c->reply->forbidden;
    }

}

#REACTIONS JS or pure form post
sub post_reactions ($c) {

    #warn $c->req->to_string;

    if ( $c->validation->csrf_protect->has_error('csrf_token') ) {
        $c->log->error("post_reactions: csrf_protect :: has_error");
        return $c->reply->forbidden;
    }

    #warn $c->dumper($c->req);
    warn $c->dumper( $c->param('reaction') );
    warn $c->dumper( decode_json $c->param('reaction') );

    my $json     = $c->param('reaction') // '{}';
    my $reaction = decode_json $json;

    my $author_id = $c->session('author_id');
    my $thread_id = $c->param('thread_id');
    my $list      = $c->session('list') // {};

    my $seq    = $reaction->{i};
    my $action = $reaction->{a};
    my $count  = $reaction->{c};

    my $is_fetch = $c->is_fetch();

    unless ( defined $author_id
        && defined $list->{$thread_id}
        && defined $seq
        && defined $action
        && defined $count )
    {

        return $is_fetch
          ? $c->render(
            json   => { error => ( $c->app->mode eq 'production' ? 'error' : 'WRONG IDs' ) },
            status => 400
          )
          : $c->reply->exception("UNKNOWN PARAMS");
    }

    #max count++ is 10
    $count = $count > 10 ? 10 : $count;

    my $new_value;

    #uuid TEXT, author_id TEXT, text TEXT, epoch INTEGER   $c->sqlite->db->query
    my $tx = $c->sqlite->db->begin;

    #action_dissat , action_sat, action_up
    my $sql_query_template =
'UPDATE messages SET _F_NAME_ = _F_NAME_ + CAST(? AS INTEGER) WHERE author_id != ? and thread = ? and seq = CAST(? AS INTEGER) RETURNING _F_NAME_';
    if ( $action =~ /dissatisfied/ ) {
        $sql_query_template =~ s/_F_NAME_/action_dissat/g;
    }
    elsif ( $action =~ /satisfied/ ) {
        $sql_query_template =~ s/_F_NAME_/action_sat/g;
    }
    elsif ( $action =~ /thumb-up/ ) {
        $sql_query_template =~ s/_F_NAME_/action_up/g;
    }
    elsif ( $action =~ /thumb-down/ ) {
        $sql_query_template =~ s/_F_NAME_/action_down/g;
    }
    elsif ( $action =~ /check/ ) {
        $sql_query_template =~ s/_F_NAME_/action_check/g;
    }
    else {
        return $c->reply->exception("UNKNOWN ACTION");
    }
    my $upd_row =
      $c->sqlite->db->query( $sql_query_template, $count, $author_id, $thread_id, $seq )->array;

    $tx->commit;

    if ($upd_row) {
        $new_value = $upd_row->[0];
        $c->log->debug(
            "post_reactions: Updated: action $action, seq $seq, count $count, new_value $new_value"
        );

        $c->event->new_reaction(
            {
                thread_id => $thread_id,
                author_id => $author_id,
                nickname  => $c->session('nickname'),
                index     => $seq,
                action    => $action,
                new_value => $new_value,
                count     => $count,
                epoch     => time_ms(),
            }
        );

        return $is_fetch
          ? $c->render(
            json => {
                index     => $seq,
                action    => $action,
                new_value => $new_value,
            },
            status => 200
          )
          : $c->redirect_to(
            $c->url_for( 'chat_ui', thread_id => $thread_id )->fragment( 'message-' . $seq ) );

    }
    else {
        $c->log->warn('post_reactions: Updated: FAILED ');
        return $is_fetch
          ? $c->render(
            json   => { error => ( $c->app->mode eq 'production' ? 'error' : 'UPDATE FAILED' ) },
            status => 400
          )
          : $c->reply->exception("UNKNOWN UNKNOWN");
    }

}

#======= SUBS OTHER ===============

sub test_thread_id_is_used( $c, $thread_id ) {
    my $sql_query = <<SQL;
SELECT count(thread )  FROM threads t  WHERE thread = ?;
SQL
    my $thread_cnt = $c->sqlite->db->query( $sql_query, $thread_id )->array->[0];
    return $thread_cnt;
}

sub board( $c, $thread_id, $thread_name, $thread_seq, $author_id ) {

    #warn $c->req->to_string;

    my $is_fetch  = $c->is_fetch();
    my $msg_index = $c->param('index');
    my $msg_after = $c->param('after');
    $c->stash( thread_name => $thread_name );
    $c->stash( last_seq    => $thread_seq );    # last SEEN seq number for UNREAD mark

    my $new_message_in_other_thread = 0;
    my $nickname                    = $c->session('nickname');
    my $is_service_chat             = $thread_id eq $srv_thread_id;

    $c->stash( thread_id => $thread_id );
    $c->stash( author_id => $author_id );
    $c->stash( nickname  => $nickname // $author_id );

    $c->stash( is_service_chat => $is_service_chat );

    my ( $operator, $seq_query ) =
        defined $msg_index ? ( '=', $msg_index )
      : defined $msg_after ? ( '>', $msg_after )
      :                      ( '>=', 0 );

    my $sql_query = <<SQL;
SELECT
    m.*,
    case when m.author_id = ? then \'right\' else \'left\' end as side,
    m2.content as reply_content,
    m2.media_type as reply_media_type,
    m2.author_id as reply_author_id,
    m2.nickname as reply_nickname
FROM messages m
LEFT JOIN messages m2
ON m.reply_to = m2.seq AND m.thread = m2.thread
WHERE m.thread = ? AND m.seq $operator CAST(? AS INTEGER)
ORDER BY m.seq DESC
LIMIT ?
SQL

    $c->log->debug(
        "GRAB MESSAGES BY author_id = $author_id, thread_id = $thread_id, seq_query = $seq_query");
    ##uuid TEXT, author_id TEXT, text TEXT, epoch INTEGER
    my $messages =
      $c->sqlite->db->query( $sql_query, $author_id, $thread_id, $seq_query, $records_num_limit )
      ->hashes;

    my $last_seq_new = -1;

    if (@$messages) {

#do not update cookie SEQ on queries with index parameter - it is just message re-request on reaction
        unless ( defined $msg_index ) {
            $last_seq_new = $messages->[0]->{seq};
            $c->session('list')->{$thread_id}->{seq} = $last_seq_new unless $is_service_chat;
            $c->res->headers->header( 'X-Last-Index-New' => $last_seq_new );

            $c->log->debug( 'LAST SEQ NEW => ' . $last_seq_new );
        }
    }

    $c->cache->no_caching;

    if ($is_fetch) {

        unless (@$messages) {
            return $c->rendered(204);
        }

        return $c->render( layout => undef, template => 'messages', messages => $messages );
    }
    else {
        return $c->render( template => 'board', messages => $messages,
            last_seq_new => $last_seq_new );
    }

}

#TODO make it shorter!!!
sub thread_id_short($thread_id) {

    #$thread_id_short = substr($thread_id, 0, 18)
    #00000000-0000-0000
    #if ($thread_id =~ /^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4})/i) {
    if ( $thread_id =~ /^([0-9a-f]{8})/i ) {
        return $1;
    }
    else {
        return;
    }
}

sub new_message( $c, $thread_id, $author_id, $content, $reply_to_id, $device, $blob, $blob_type,
    $nickname )
{
#app->log->debug(join ' ', 'Insert to messages', $thread_id, $author_id, $content, ($reply_to_id // -1), $device);
    app->log->debug( join ' ', 'Insert to messages (thread_id, author_id, reply_to_id)',
        $thread_id, $author_id, ( $reply_to_id // 'no reply-to id' ) );
    my $sql_seq = <<SQL;
    INSERT INTO threads (thread) VALUES (?)
    ON CONFLICT(thread) DO UPDATE SET seq = seq + 1
    WHERE lck = 0
    RETURNING seq;
SQL
    my $sql_rec = <<SQL;
    INSERT INTO messages
        (seq, thread, author_id, content, epoch, reply_to, device, media, media_type, nickname)
    VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    RETURNING seq;
SQL
    my $sql_del = <<SQL;
    DELETE FROM messages WHERE thread = ? AND seq <= CAST(? AS INTEGER)
SQL

    my $epoch = time_ms();

    my $tx = app->sqlite->db->begin;
    my $err;
    my $seq;

    my $ok = eval {
        my $returning1 = app->sqlite->db->query( $sql_seq, $thread_id )->array;
        my $seq_next   = $returning1->[0];
        die 'Thread is locked' unless ( defined $seq_next );

        my $returning2 = app->sqlite->db->query(
            $sql_rec,     $seq_next, $thread_id, $author_id, $content, $epoch,
            $reply_to_id, $device,   $blob,      $blob_type, $nickname
        )->array;
        $seq_next = $returning2->[0];
        die 'Message insert failed' unless ( defined $seq_next );
        $tx->commit;
        $seq = $seq_next;
        1;
    };
    unless ($ok) {
        $err = $@;
        my $tmp = eval { $tx->rollback; 1; };
        app->log->error( 'Insert to messages FAILED: ', $err );
        return;
    }
    else {
        app->log->debug( 'Insert to messages SUCCESS. ID = ' . $seq );

        #nofity only non SRV
        app->event->new_message(
            {
                thread_id => $thread_id,
                author_id => $author_id,
                nickname  => $nickname,
                seq       => $seq,
                epoch     => $epoch,
            }
        ) if $thread_id ne $srv_thread_id;

        admin_notify(
            $c, 'new_thread',
            thread_id => $thread_id,
            author_id => $author_id,
            nickname  => $nickname
        ) if $seq == 0;
    }

    return $seq;
}

sub cleanup_task ( $initial = 0 ) {

    my $c                = app->build_controller;
    my $sql_thread_limit = <<SQL;
DELETE FROM messages
WHERE rowid IN (
    SELECT rowid
    FROM (
             SELECT rowid, ROW_NUMBER() OVER (PARTITION BY thread ORDER BY seq DESC) AS rn
             FROM messages
         )
    WHERE rn > CAST(? AS INTEGER)
)
SQL

    my $sql_epoch_limit = <<SQL;
DELETE FROM messages WHERE epoch < CAST(? AS INTEGER)
SQL

    #my $potential_thread_cnt = $sql->db->query($sql_thread_rowids0, 12)->hashes;
    #app->log->warn(app->dumper(@$potential_thread_cnt));

    #return;
    my $cutoff_time = time() - $storage_limit;
    my $timestamp   = strftime "%Y-%m-%dT%H:%M:%SZ", gmtime($cutoff_time);
    my $rows1       = $c->sqlite->db->query( $sql_epoch_limit, $cutoff_time )->rows;
    $c->log->info(
        "recurring CLEANUP TASK: cutoff time $timestamp ($cutoff_time), deleted rows $rows1");

    my $rows2 = $c->sqlite->db->query( $sql_thread_limit, $records_num_limit )->rows;
    $c->log->info("recurring CLEANUP TASK: record limit ($records_num_limit), deleted rows $rows2");

    my $thread_cnt =
      $c->sqlite->db->query( 'select count (DISTINCT thread) from messages WHERE thread != ?',
        $srv_thread_id )->array;
    my $threads = $c->sqlite->db->query(
'SELECT thread, COUNT(*) as cnt FROM messages WHERE thread != ? GROUP BY thread ORDER BY COUNT(*) DESC LIMIT 5',
        $srv_thread_id
    )->hashes;
    my $more = ( $thread_cnt->[0] > @$threads );

    #app->log->debug("recurring CLEANUP TASK: report. more: > $more");

    my $txt = $c->render_to_string(
        'server_stat',
        format    => 'txt',
        timestamp => $timestamp,
        rows1     => $rows1,
        rows2     => $rows2,
        threads   => $threads,
        total     => $thread_cnt->[0],
        more      => $more
    );

    #app->log->warn(app->dumper($threads));

    new_message( $c, $srv_thread_id, $srv_author_id, $txt, undef, '', undef, 0, 'System' );

    if ($initial) {

        #on before_server_start event
        new_message( $c, $srv_thread_id, $srv_author_id, 'Server started',
            undef, '', undef, 0, 'System' );
    }

}

sub webm {
    my $stdin_data_type = shift;
    my $stdin_data      = shift;

    my $webm_output;
    my $stderr_data;

# ffmpeg -i input.webm -af "silenceremove=start_periods=1:start_threshold=-50dB, volume=0.8, equalizer=f=2500:width_type=h:width=100:g=3, highpass=f=80, dynaudnorm=g=5" output.webm
# ffmpeg -i input.mp3  -af "silenceremove=start_periods=1:start_threshold=-50dB,highpass=f=80,equalizer=f=2500:width_type=h:width=100:g=3,volume=0.8,dynaudnorm=g=5" output.mp3
# ffmpeg -i input.mp3  -af "silenceremove=start_periods=1:start_threshold=-50dB,highpass=f=80,equalizer=f=2500:width_type=h:width=100:g=3,volume=0.8,loudnorm" output.mp3
#ffmpeg -i input.webm -af "highpass=f=80,afftdn,silenceremove=start_periods=1:start_threshold=-45dB:stop_periods=1:stop_threshold=-45dB:stop_duration=1,speechnorm=p=0.9:e=4,equalizer=f=2500:width_type=h:width=100:g=3,loudnorm=I=-16:TP=-1.5" output.webm
#ffmpeg -f mp4 -i pipe:0 -c:a libopus -f webm pipe:1 < orig.mp4 > con.webm
#run3(
#    ['ffmpeg', '-t', '30', '-f', $stdin_data_type, '-i', 'pipe:0', '-c:a', 'libopus', '-af', 'loudnorm', '-b:a', '32k', '-f', 'webm', 'pipe:1'],
#    \$stdin_data, \$webm_output, \$stderr_data
#);
    run3(
        [
            'ffmpeg',
            '-t',
            '30',
            '-f',
            $stdin_data_type,
            '-i',
            'pipe:0',
            '-ac',
            '1',
            '-c:a',
            'libopus',
            '-af',
'highpass=f=80,afftdn,silenceremove=start_periods=1:start_threshold=-45dB,speechnorm=p=0.8:e=2,equalizer=f=2500:width_type=h:width=100:g=3,loudnorm=I=-16:TP=-1.5',
            '-b:a',
            '48k',
            '-f',
            'webm',
            'pipe:1'
        ],
        \$stdin_data,
        \$webm_output,
        \$stderr_data
    );

    return $webm_output;
}

sub uuid_to_words ($whole_bytes) {

    my @phrases_hex = uuid_to_hex_words( $whole_bytes, 6 );
    my @phrases_bip = uuid_to_bip_words($whole_bytes);

    return ( \@phrases_hex, \@phrases_bip );
}

sub uuid_to_bip_words ($whole_bytes) {

    #human readable BIP39 words (uuid+sing)
    my $whole_bytes_bits = unpack( "B*", $whole_bytes );
    die "MODULO 11!!!" if length($whole_bytes_bits) % 11 != 0;
    my @chunks      = $whole_bytes_bits =~ /.{11}/g;
    my @phrases_bip = map { $bip39words[ oct( "0b" . $_ ) ] } @chunks;
    return @phrases_bip;
}

sub uuid_to_hex_words ( $whole_bytes, $chunk_size = 4 ) {

    #human readable hex words (uuid+sing)
    my $whole_bytes_hex = unpack( 'H*', $whole_bytes );
    my @phrases_hex     = $whole_bytes_hex =~ /.{,$chunk_size}/g;
    return @phrases_hex;
}

sub uuid_to_signed ( $c, $uuid_orig, $secret = $sign_regular_secret ) {

    my $sign_size = 17;                      # 6 or 17 to match bip39 words
    my $uuid_hex  = $uuid_orig =~ s/-//gr;

    #TODO: INSTEAD OF MANUAL PARSE - USE LIB
    #my $bytes2;
    #if (UUID::parse($uuid_orig, $bytes2) == 0) {
    #    say unpack('H*', $bytes2);
    #}

    #hex to bytes
    my $uuid_bytes = pack( "H*", $uuid_hex );

    #sign on UUID bytes
    my $sign_bytes = hmac_sha1( $uuid_bytes, $secret );

    #cut 6 bytes (to make whole data size multiple of 11 bits)
    $sign_bytes = substr( $sign_bytes, 0, $sign_size );
    my $sing_hex = unpack( 'H*', $sign_bytes );

    #now $bytes and $sign of same type

    #my $whole_bytes = $bytes . $sign;
    #my $whole_bytes_hex = unpack( 'H*',$whole_bytes);
    #my $uuid_signed = $uuid_orig.'-'.$sing_hex;
    return ( $sing_hex, $uuid_bytes, $sign_bytes );
}

sub uuid_signed_test ( $c, $uuid, $sign_hex, $secret = $sign_regular_secret ) {

    # expectation of good HEX 12 or 34 characters (6 or 17 byte) hardcoded to 11 bit step
    my ( $sign_check, $uuid_bytes, $sign_bytes ) = uuid_to_signed( $c, $uuid, $secret );
    return Mojo::Util::secure_compare( $sign_hex, $sign_check );
}

sub words_to_uuid_lc ( $c, @words ) {

    # expect low case alphabet strings

    my @bits = ();

    # @bip39words
    # %bip39idx
    # %bip39idx4

    for my $word (@words) {

        #test first 4 chars to avoid any typo in the rest chars
        my $index = $bip39idx4{ substr( $word, 0, 4 ) };
        return unless defined $index;

        push @bits, sprintf( "%011b", $index );
    }

    my $total_bits = join '', @bits;

    my $uuid_bits = substr( $total_bits, 0, 128 );
    my $sign_bits = substr( $total_bits, 128 );

    my $uuid_bytes = pack( "B*", $uuid_bits );
    my $sign_bytes = pack( "B*", $sign_bits );

    #TODO: INSTEAD OF manual restore - use LIB
    #my $uuid_str;
    #if (UUID::unparse($bytes2,$uuid_str) == 0) {
    #    say "restored UUID $uuid_str";
    #}

    my $uuid_bytes_hex = unpack( "H*", $uuid_bytes );
    my $sign_bytes_hex = unpack( "H*", $sign_bytes );
    my $recovered_uuid = $uuid_bytes_hex =~ s/^(.{8})(.{4})(.{4})(.{4})(.{12})$/$1-$2-$3-$4-$5/r;

    if (   defined $recovered_uuid
        && defined $sign_bytes_hex
        && length($recovered_uuid) > 0
        && length($sign_bytes_hex) > 0 )
    {
        return ( $recovered_uuid, $sign_bytes_hex );
    }
    return;
}

sub words_hex_to_uuid_lc ( $c, @words ) {

    # expect trusted HEX strings 6x11
    #no signature test. just redirect to get_join

    my $total_bytes_hex = join '', @words;

    #1C22ED68 835F 4787 BB74 09087D2AF438   6F063B17F83DD0FCD994139FBAED842684
    return
      unless $total_bytes_hex =~
      /^([0-9a-f]{8})([0-9a-f]{4})([0-9a-f]{4})([0-9a-f]{4})([0-9a-f]{12})([0-9a-f]{34})$/;

    my $uuid           = "$1-$2-$3-$4-$5";
    my $sign_bytes_hex = $6;

    return ( $uuid, $sign_bytes_hex );
}

sub parce_words_input ( $c, $message ) {
    $message = lc $message;

    #extract words
    my @words = $message =~ /(\S+)/g;

    if ( @words == 24 ) {

        #probably BIP39 words
        $c->log->debug("parce_words_input: BIP39 words");
        return words_to_uuid_lc( $c, @words );
    }
    elsif ( @words == 11 ) {

        # 17 bytes sign (11x6 chars words)
        $c->log->debug("parce_words_input: 11 HEX 6 char words");
        return words_hex_to_uuid_lc( $c, @words );
    }
    else {
        $c->log->debug("parce_words_input: something else - ignore");
    }
    return;
}

sub export_all ( $c, $author_id, $list ) {
    $c->log->debug('home export ALL START');

    #$c->log->debug($c->dumper($c->session));

    my @sorted_thread_list = map {
        my $thread_id = $_;
        my ( $sing_hex, $uuid_bytes, $sign_bytes ) = uuid_to_signed( $c, $thread_id );
        my @phrases_words = uuid_to_bip_words( $uuid_bytes . $sign_bytes );
        +{
            thread_id      => $thread_id,
            thread_id_sign => $sing_hex,
            words          => \@phrases_words,
            %{ $list->{$thread_id} }
        }
    } sort { $a cmp $b } grep { $_ ne $srv_thread_id } keys %$list;

    #my ($sing_hex, $uuid_bytes, $sign_bytes) = uuid_to_signed($c, $thread_id);
    #my ($phrases_hex, $phrases_words) = uuid_to_words($uuid_bytes . $sign_bytes);

    #$c->log->debug($c->dumper(\@sorted_thread_list));

#$c->render(template => 'export_all', author_id_signed => $c->token_sign($author_id), sorted_thread_list => \@sorted_thread_list);

    my $json_data = {
        authorId => $c->token_sign($author_id),
        threads  => [
            map { +{ name => $_->{name}, id => $_->{thread_id}, sign => $_->{thread_id_sign} } }
              @sorted_thread_list
        ]
    };

    $c->respond_to(
        json => { json => $json_data },
        html => {
            layout             => 'minimal',
            home               => 'Export ALL',
            template           => 'export_all',
            author_id_signed   => $c->token_sign($author_id),
            sorted_thread_list => \@sorted_thread_list,
            json_data          => encode_json($json_data)
        },
        any => { text => 'Unsupported format', status => 415 }
    );

}

# EPOCH in Milliseconds
sub time_ms { int( Time::HiRes::time() * 1000 ) }

# delete all cookies
sub purge_all_cookies ($c) {
    my $hdr = $c->req->headers->cookie // '';

    #$c->log->warn( $c->dumper($hdr) );
    for my $pair ( split /;\s*/, $hdr ) {
        my ($name) = split /=/, $pair, 2;
        next unless defined $name && length $name;
        $c->cookie(
            $name => '',
            {
                expires => 'Thu, 01 Jan 1970 00:00:00 GMT',
                path    => '/',
                domain  => $cookie_domain
            }
        );

    }
    $c->res->headers->header( 'Clear-Site-Data' => '"cookies", "storage"' );

    #$c->redirect_to('/');
}

sub notify_config ($c) {
    my $n     = $c->app->config->{'notification'} or return;
    my $email = $n->{'email'};
    return unless defined $email && length $email;
    my $z = $n->{'zoho'} or return;
    return unless $z->{'api_url'} && $z->{'api_key'} && $z->{'sdomain'};
    return { email => $email, %$z };
}

#%args: $author_id $nickname $thread_id
sub admin_notify( $c, $type, %args ) {
    my $cfg = notify_config($c) or do { $c->log->debug('admin_notify: notify disabled'); return };

    my $timestamp = $c->iso_time( time() );
    my ( $html, $subject );
    if ( $type eq 'new_thread' ) {

        $subject = 'New thread';
        $html    = $c->render_to_string(
            'notify_new_thread',
            format    => 'html',
            title     => $title,
            timestamp => $timestamp,
            %args
        );
    }
    else {
        $c->log->error('admin_notify: unknown type');
        return;
    }
    email_zoho_promise( $c->app->ua, $cfg, $subject, $html )->then(
        sub ($tx) {
            my $code = $tx->result->code;
            $c->log->error("admin_notify: $code")
              unless $tx->result->is_success;
        }
    )->catch(
        sub ($err) {
            $c->log->error("admin_notify failed: $err");
        }
    );
}

sub email_zoho_promise ( $ua, $cfg, $subject, $htmlbody ) {

    my $data = {
        from => {
            address => 'noreply.board@' . $cfg->{sdomain},
            name    => $title
        },
        to       => [ { email_address => { address => $cfg->{email} } } ],
        subject  => $subject,
        htmlbody => $htmlbody,
    };

    return $ua->post_p(
        $cfg->{api_url} => {
            'Authorization' => $cfg->{api_key},
            'Content-Type'  => 'application/json; charset=utf-8',
            'Accept'        => 'application/json',
        } => json => $data
    );
}
