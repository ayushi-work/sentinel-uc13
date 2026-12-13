#!/usr/bin/env bash
set -euo pipefail
# Versioned release archive with independently recorded SHA-256.
version=0.77.0
archive="trivy_${version}_Linux-64bit.tar.gz"
curl --fail --silent --show-error --location "https://github.com/aquasecurity/trivy/releases/download/v${version}/${archive}" -o "/tmp/$archive"
printf '%s  %s\n' c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6 "/tmp/$archive" | sha256sum --check -
tar -xzf "/tmp/$archive" -C /usr/local/bin trivy
GOBIN=/usr/local/bin go install golang.org/x/vuln/cmd/govulncheck@v1.11.0
