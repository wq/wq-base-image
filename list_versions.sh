#!/bin/bash

# Version of an installed Debian package (empty if not installed)
pkg_version() {
    dpkg-query -W -f='${db:Status-Status} ${Version}\n' "$1" 2>/dev/null |
        awk '$1 == "installed" { print $2; exit }' |
        sed 's/^[0-9]*://'  # drop epoch, e.g. 1:10.0p1-7 -> 10.0p1-7
}

# Name of the first installed package matching a pattern
# (e.g. libgdal36, whose ABI suffix changes between Debian releases)
pkg_name() {
    dpkg-query -W -f='${db:Status-Status} ${Package}\n' "$1" 2>/dev/null |
        awk '$1 == "installed" { print $2; exit }'
}

# Print a value, or a placeholder if the command/package is missing
or_missing() {
    echo "${1:-not installed}"
}

. /etc/os-release
DEBIAN_CODENAME="${VERSION_CODENAME^}"
DEBIAN_VERSION=$(cat /etc/debian_version)
PYTHON_VERSION=$(python3 --version 2>/dev/null | awk '{print $2}')
PIP_VERSION=$(python3 -m pip --version 2>/dev/null | awk '{print $2}')
NODE_VERSION=$(node --version 2>/dev/null | sed 's/^v//')
NPM_VERSION=$(npm --version 2>/dev/null)
PSQL_VERSION=$(psql --version 2>/dev/null | awk '{print $3}')
SPATIALITE_VERSION=$(pkg_version libsqlite3-mod-spatialite)
GDAL_PACKAGE=$(pkg_name 'libgdal[0-9]*')
GDAL_VERSION=$([ -n "$GDAL_PACKAGE" ] && pkg_version "$GDAL_PACKAGE")
SSHD_VERSION=$(pkg_version openssh-server)

echo "## Software Versions"
echo ""
echo "Software | Version | Notes"
echo "--- | --- | ---"
echo "Debian | $DEBIAN_VERSION | $DEBIAN_CODENAME"
echo "Python | $(or_missing "$PYTHON_VERSION") | Official Dockerhub image"
echo "Pip | $(or_missing "$PIP_VERSION") | Official Dockerhub image"
echo "Node.js | $(or_missing "$NODE_VERSION") | Installed from NodeSource"
echo "NPM | $(or_missing "$NPM_VERSION") | Installed from NodeSource"
echo "GDAL | $(or_missing "$GDAL_VERSION") | ${GDAL_PACKAGE:-libgdal}"
echo "SpatiaLite | $(or_missing "$SPATIALITE_VERSION") | libsqlite3-mod-spatialite"
echo "PostgreSQL | $(or_missing "$PSQL_VERSION") | postgresql-client"
echo "OpenSSH Server | $(or_missing "$SSHD_VERSION") | Only in ghcr.io/wq/ssh"
echo ""
