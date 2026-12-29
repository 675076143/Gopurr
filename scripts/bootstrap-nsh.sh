#!/usr/bin/env bash
# Download the pinned NSH SDK into this checkout; never install globally.
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
version="0.11.1"
embed_ios_sha256="3d01eb66dca7d8f3402506ca27c8c5fe0778e7606e972faf5f62d4787e1d6541"
embed_android_sha256="9102f125ad1effbe613f8ba07bb566d066819c179c7f1775907211337ca4e2c8"
cache_dir="$project_dir/.cache/nsh"
cli_path="$cache_dir/nsh/bin/nsh"

host_os="$(uname -s)"
host_arch="$(uname -m)"
if [[ "$host_os" == Darwin && "$host_arch" == arm64 ]]; then
  platform="macos-arm64"
  archive_name="nsh-macos-arm64.tar.gz"
  expected_sha256="d9256eac09a4ace10a65efadf1b0251a7bd8da655676c7fa828d42bcad7ecbbd"
  default_embeds="none"
elif [[ "$host_os" == Linux && ( "$host_arch" == x86_64 || "$host_arch" == amd64 ) ]]; then
  platform="linux-x86_64"
  archive_name="nsh-linux-x86_64.tar.gz"
  expected_sha256="2458511b198e31e2c561a5ca4ac34bc84d0f4bcf3359eff6980d3c23385087b5"
  default_embeds="android"
else
  echo "This bootstrap currently supports macOS Apple Silicon and Linux x86_64." >&2
  exit 1
fi
archive_path="$cache_dir/download/$archive_name"

embeds_spec="${NSH_BOOTSTRAP_EMBEDS:-$default_embeds}"
want_ios=0
want_android=0
case "$embeds_spec" in
  all)
    want_ios=1
    want_android=1
    ;;
  none|"")
    ;;
  *)
    IFS=',' read -ra embed_tokens <<< "$embeds_spec"
    for raw_token in "${embed_tokens[@]}"; do
      token="${raw_token//[[:space:]]/}"
      case "$token" in
        "") ;;
        ios) want_ios=1 ;;
        android) want_android=1 ;;
        *)
          echo "Unsupported NSH embed target: $token (expected ios, android, all, or none)" >&2
          exit 1
          ;;
      esac
    done
    ;;
esac

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

fetch() {
  local asset="$1" out="$2" digest="$3"
  local path="$cache_dir/download/$out"
  mkdir -p "$cache_dir/download"
  if [[ -f "$path" ]] && [[ "$(sha256_file "$path")" == "$digest" ]]; then
    return 0
  fi
  # The browser download redirect can return 504 even while the release API
  # serves the same immutable asset. Hosted jobs have a read-only GH_TOKEN;
  # keep curl available for local machines without an authenticated gh CLI.
  if command -v gh >/dev/null 2>&1 && \
     [[ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
    GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}" gh release download "v$version" --repo longbridge/nsh \
      --pattern "$asset" --output "$path.part" --clobber
  else
    curl --fail --location --retry 5 --retry-all-errors --connect-timeout 20 \
      "https://github.com/longbridge/nsh/releases/download/v$version/$asset" \
      --output "$path.part"
  fi
  mv "$path.part" "$path"
  if [[ "$(sha256_file "$path")" != "$digest" ]]; then
    echo "NSH archive checksum mismatch: $asset" >&2
    exit 1
  fi
}

cli_stamp="$cache_dir/verified-$version-cli-$platform"
ios_stamp="$cache_dir/verified-$version-embed-ios"
android_stamp="$cache_dir/verified-$version-embed-android"

cli_ready=0
if [[ -x "$cli_path" && -f "$cli_stamp" && "$(cat "$cli_stamp")" == "$expected_sha256" ]]; then
  cli_ready=1
fi

ios_ready=1
if [[ "$want_ios" == 1 ]]; then
  if [[ ! -f "$ios_stamp" || "$(cat "$ios_stamp")" != "$embed_ios_sha256" || ! -d "$cache_dir/nsh/embed/ios/NativeShell.xcframework" ]]; then
    ios_ready=0
  fi
fi

android_ready=1
if [[ "$want_android" == 1 ]]; then
  if [[ ! -f "$android_stamp" || "$(cat "$android_stamp")" != "$embed_android_sha256" || ! -f "$cache_dir/nsh/embed/android/nsh.aar" ]]; then
    android_ready=0
  fi
fi

if [[ "$cli_ready" == 1 && "$ios_ready" == 1 && "$android_ready" == 1 ]]; then
  if [[ "${NSH_BOOTSTRAP_PRUNE_DOWNLOADS:-0}" == 1 ]]; then
    rm -rf "$cache_dir/download"
  fi
  printf '%s\n' "$cli_path"
  exit 0
fi

if [[ "$cli_ready" == 0 ]]; then
  fetch "$archive_name" "$archive_name" "$expected_sha256"
  rm -rf "$cache_dir/nsh" "$cache_dir"/verified-"$version"-*
  mkdir -p "$cache_dir/nsh"
  tar -xzf "$archive_path" -C "$cache_dir"
  if [[ "$("$cli_path" --version)" != "nsh $version (9b9260c)" ]]; then
    echo "Unexpected NSH version in the downloaded SDK." >&2
    exit 1
  fi
  printf '%s\n' "$expected_sha256" > "$cli_stamp"
fi

if [[ "$want_ios" == 1 && "$ios_ready" == 0 ]]; then
  fetch "nsh-embed-ios.zip" "nsh-embed-ios.zip" "$embed_ios_sha256"
  rm -rf "$cache_dir/nsh/embed/ios" "$cache_dir/nsh/embed/ios-tmp"
  mkdir -p "$cache_dir/nsh/embed/ios"
  unzip -q -o "$cache_dir/download/nsh-embed-ios.zip" -d "$cache_dir/nsh/embed/ios-tmp"
  cp -R "$cache_dir/nsh/embed/ios-tmp/nsh-embed-ios/." "$cache_dir/nsh/embed/ios/"
  rm -rf "$cache_dir/nsh/embed/ios-tmp"
  if [[ ! -d "$cache_dir/nsh/embed/ios/NativeShell.xcframework" ]]; then
    echo "The NSH iOS embedding SDK is incomplete." >&2
    exit 1
  fi
  printf '%s\n' "$embed_ios_sha256" > "$ios_stamp"
fi

if [[ "$want_android" == 1 && "$android_ready" == 0 ]]; then
  fetch "nsh-embed-android.zip" "nsh-embed-android.zip" "$embed_android_sha256"
  rm -rf "$cache_dir/nsh/embed/android" "$cache_dir/nsh/embed/android-tmp"
  mkdir -p "$cache_dir/nsh/embed/android"
  unzip -q -o "$cache_dir/download/nsh-embed-android.zip" -d "$cache_dir/nsh/embed/android-tmp"
  cp -R "$cache_dir/nsh/embed/android-tmp/nsh-embed-android/." "$cache_dir/nsh/embed/android/"
  rm -rf "$cache_dir/nsh/embed/android-tmp"
  if [[ ! -f "$cache_dir/nsh/embed/android/nsh.aar" ]]; then
    echo "The NSH Android embedding SDK is incomplete." >&2
    exit 1
  fi
  printf '%s\n' "$embed_android_sha256" > "$android_stamp"
fi

if [[ "${NSH_BOOTSTRAP_PRUNE_DOWNLOADS:-0}" == 1 ]]; then
  rm -rf "$cache_dir/download"
fi

printf '%s\n' "$cli_path"
