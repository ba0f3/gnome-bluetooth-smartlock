#!/bin/sh
# Smoke test: upgrade the bt-rssi .deb from a released version to a new build.
#
# Usage: tools/test-deb-upgrade.sh OLD.deb NEW.deb [IMAGE]
#
# The test installs OLD.deb in a clean container, then NEW.deb, and checks
# that apt really upgraded the package. The container has no running systemd,
# so the maintainer scripts skip the operations on live services.
set -eu

if [ "$#" -lt 2 ]; then
    echo "usage: $0 OLD.deb NEW.deb [IMAGE]" >&2
    exit 2
fi

old_deb=$(realpath "$1")
new_deb=$(realpath "$2")
image=${3:-ubuntu:24.04}

old_version=$(dpkg-deb -f "$old_deb" Version)
new_version=$(dpkg-deb -f "$new_deb" Version)

if ! dpkg --compare-versions "$new_version" gt "$old_version"; then
    echo "FAIL: new version $new_version is not greater than $old_version; apt does not upgrade" >&2
    exit 1
fi

docker run --rm \
    -v "$old_deb:/pkgs/old.deb:ro" \
    -v "$new_deb:/pkgs/new.deb:ro" \
    -e NEW_VERSION="$new_version" \
    "$image" sh -euc '
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq
        apt-get install -y -qq /pkgs/old.deb >/dev/null
        apt-get install -y -qq /pkgs/new.deb >/dev/null

        installed=$(dpkg-query -W -f="\${Version}" bt-rssi)
        if [ "$installed" != "$NEW_VERSION" ]; then
            echo "FAIL: installed version is $installed, expected $NEW_VERSION" >&2
            exit 1
        fi

        for f in \
            /usr/bin/bt-rssi \
            /usr/lib/systemd/system/bt-rssi.service \
            /usr/lib/sysusers.d/bt-rssi.conf \
            /usr/share/dbus-1/system-services/org.gnome.BluetoothRSSI.service \
            /etc/dbus-1/system.d/org.gnome.BluetoothRSSI.conf
        do
            test -f "$f" || { echo "FAIL: $f is missing" >&2; exit 1; }
        done

        # Paths of the old package that the new package does not ship.
        if [ -e /share/dbus-1/system-services/org.gnome.BluetoothRSSI.service ]; then
            echo "FAIL: the file from the old path /share/dbus-1 is still installed" >&2
            exit 1
        fi

        getent passwd bt-rssi >/dev/null || { echo "FAIL: user bt-rssi is missing" >&2; exit 1; }

        echo "OK: upgraded bt-rssi to $installed"
    '
