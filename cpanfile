# REQUIREMENTS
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



# Mojolicious framework and plugins
requires 'Mojolicious', '>= 9.0';
requires 'Mojolicious::Plugin::SQLite';
requires 'Mojolicious::Plugin::JSON';
requires 'Mojolicious::Plugin::Cache';
requires 'Mojolicious::Plugin::File';
requires 'Mojolicious::Plugin::EventEmitter';
requires 'Mojolicious::Plugin::TemplateToolkit';
requires 'Mojolicious::Plugin::Config';


requires 'Cpanel::JSON::XS';

# Encoding
requires 'MIME::Base64';
requires 'Encode';

# System
requires 'POSIX';
requires 'UUID'
requires 'Time::Duration'
requires 'HTML::Entities'
requires 'Digest::SHA'
requires 'Imager'
requires 'IPC::Run3'
requires 'Time::HiRes'
requires 'Crypt::URandom'
requires 'MIME::Base64::URLSafe'

requires 'Mojo::SQLite';
requires 'Mojo::JSON';
requires 'Mojo::Cache';
requires 'Mojo::File';
requires 'Mojo::EventEmitter';
requires 'Crypt::Bcrypt';
requires 'SVG::Barcode::QRCode';


