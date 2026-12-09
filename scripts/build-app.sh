#!/bin/bash

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd -- "${script_dir}/.." && pwd)"
app_name="OpenTermHere"
app_dir="${repo_dir}/dist/${app_name}.app"

cd "${repo_dir}"

swift build -c release
build_dir="$(swift build -c release --show-bin-path)"

rm -rf "${app_dir}"
mkdir -p "${app_dir}/Contents/MacOS"
mkdir -p "${app_dir}/Contents/Resources"

cp "${build_dir}/${app_name}" "${app_dir}/Contents/MacOS/${app_name}"
cp "${repo_dir}/Resources/Info.plist" "${app_dir}/Contents/Info.plist"
cp "${repo_dir}/Resources/config.json" "${app_dir}/Contents/Resources/config.json"
chmod +x "${app_dir}/Contents/MacOS/${app_name}"

# Keep local rebuilds under the same identity instead of the default ad-hoc
# requirement, which pins privacy permissions to one executable's cdhash.
codesign --force --sign - \
    --identifier com.opentermhere.app \
    --requirements '=designated => identifier "com.opentermhere.app"' \
    "${app_dir}"

echo "Built ${app_dir}"
echo "Launch it from a permanent location, then follow its permissions window."
