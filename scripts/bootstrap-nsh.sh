#!/usr/bin/env bash
# Download the pinned NSH SDK into this checkout; never install globally.
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
version="0.12.0"
embed_ios_sha256="9fced4e1a3a887438ed2b417531c5bc59ad8ec2d256e342da302373efbad9d20"
embed_android_sha256="ee26cd193524c8117a3e01326942d1c3b61872ddf0dd88f1b31b57998711cf1c"
# Prebuilt Android runtime pieces. `nsh package` links libnsh.so from the
# link kit, so the APK keeps only the nsh/base parts the UI imports. That
# link does not compile NSH and does not need the NDK.
android_runtime_sha256="85c901d5de71bb87174be1cb613e275cbae41036c19d3d84cb9bb280d581a3dc"
android_link_kit_sha256="4cacf021fc18a976ec61236c8f174bbbcb6a45473a5f203421d109eb6bda84c2"
macos_linker_sha256="101bd5de2e31ef2705f983c02e4d724d3b682c1b93a61c2a6ba4785828f627a8"
linux_linker_sha256="da28e9447d87c2bb8c224c0d679c35c4317eaddceaa8f6afb681db219057eac3"
cache_dir="$project_dir/.cache/nsh"
cli_path="$cache_dir/nsh/bin/nsh"

host_os="$(uname -s)"
host_arch="$(uname -m)"
if [[ "$host_os" == Darwin && "$host_arch" == arm64 ]]; then
  platform="macos-arm64"
  archive_name="nsh-macos-arm64.tar.gz"
  expected_sha256="630bf19f5a5c056029a3d6d87053ba3432773b0d5abc936663c8932dd75ed5b2"
  default_embeds="none"
elif [[ "$host_os" == Linux && ( "$host_arch" == x86_64 || "$host_arch" == amd64 ) ]]; then
  platform="linux-x86_64"
  archive_name="nsh-linux-x86_64.tar.gz"
  expected_sha256="51bfac1ad4a0cda659142aa786fb90de2f141ef26c8c93571348c13a9a693cb0"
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

want_link=0
if [[ "${NSH_BOOTSTRAP_ANDROID_LINK:-0}" == 1 ]]; then
  want_link=1
  want_android=1
fi
if [[ "$host_os" == Darwin && "$host_arch" == arm64 ]]; then
  linker_name="macos-linker"
  linker_asset="nsh-macos-linker.tar.gz"
  linker_sha256="$macos_linker_sha256"
  linker_marker="runtime/macos/nsh-macos-app.link/linker/bin/rust-lld"
elif [[ "$host_os" == Linux && ( "$host_arch" == x86_64 || "$host_arch" == amd64 ) ]]; then
  linker_name="linux-linker"
  linker_asset="nsh-linux-linker.tar.gz"
  linker_sha256="$linux_linker_sha256"
  linker_marker="runtime/linux/nsh-linux-app.link/linker/bin/ld.lld"
else
  linker_name=""
  linker_asset=""
  linker_sha256=""
  linker_marker=""
fi

install_component() {
  local name="$1" asset="$2" digest="$3" marker="$4"
  local stamp="$cache_dir/verified-$version-component-$name"
  if [[ -f "$stamp" && "$(cat "$stamp")" == "$digest" && -e "$cache_dir/nsh/$marker" && -f "$cache_dir/nsh/components/$name.json" ]]; then
    return 0
  fi
  fetch "$asset" "$asset" "$digest"
  tar -xzf "$cache_dir/download/$asset" -C "$cache_dir"
  if [[ ! -e "$cache_dir/nsh/$marker" || ! -f "$cache_dir/nsh/components/$name.json" ]]; then
    echo "NSH component is incomplete: $name" >&2
    exit 1
  fi
  printf '%s\n' "$digest" > "$stamp"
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

link_ready=1
if [[ "$want_link" == 1 ]]; then
  if [[ -z "$linker_name" ]]; then
    echo "Android link kit is not published for this host." >&2
    exit 1
  fi
  link_stamp_runtime="$cache_dir/verified-$version-component-android"
  link_stamp_kit="$cache_dir/verified-$version-component-android-link-kit"
  link_stamp_linker="$cache_dir/verified-$version-component-$linker_name"
  if [[ ! -f "$link_stamp_runtime" || "$(cat "$link_stamp_runtime")" != "$android_runtime_sha256" \
    || ! -f "$cache_dir/nsh/runtime/android/release/lib/arm64-v8a/libnsh.so" \
    || ! -f "$link_stamp_kit" || "$(cat "$link_stamp_kit")" != "$android_link_kit_sha256" \
    || ! -f "$cache_dir/nsh/runtime/android/release/link/arm64-v8a/link.rsp" \
    || ! -f "$link_stamp_linker" || "$(cat "$link_stamp_linker")" != "$linker_sha256" \
    || ! -e "$cache_dir/nsh/$linker_marker" ]]; then
    link_ready=0
  fi
fi

if [[ "$cli_ready" == 1 && "$ios_ready" == 1 && "$android_ready" == 1 && "$link_ready" == 1 ]]; then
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
  if [[ "$("$cli_path" --version)" != "nsh $version (7b4d3a7)" ]]; then
    echo "Unexpected NSH version in the downloaded SDK." >&2
    exit 1
  fi
  printf '%s\n' "$expected_sha256" > "$cli_stamp"
  # A new CLI replaces the distribution directory, including components.
  ios_ready=0
  android_ready=0
  link_ready=0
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

if [[ "$want_link" == 1 && "$link_ready" == 0 ]]; then
  install_component android "nsh-android.tar.gz" "$android_runtime_sha256" \
    "runtime/android/release/lib/arm64-v8a/libnsh.so"
  install_component android-link-kit "nsh-android-link-kit.tar.gz" "$android_link_kit_sha256" \
    "runtime/android/release/link/arm64-v8a/link.rsp"
  install_component "$linker_name" "$linker_asset" "$linker_sha256" "$linker_marker"
fi

if [[ "${NSH_BOOTSTRAP_PRUNE_DOWNLOADS:-0}" == 1 ]]; then
  rm -rf "$cache_dir/download"
fi

printf '%s\n' "$cli_path"
