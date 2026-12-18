#!/usr/bin/env bash
# One-time release signing for Roga-666/Dinner-Spinner.
# Follows the same layout and secret naming as setup-android-app-signing.sh.
# Only acts on Dinner-Spinner; never touches the other apps or F-Droid repo key.
set -euo pipefail
umask 077

owner="Roga-666"
app="Dinner-Spinner"
repo="$owner/$app"
keydir="$HOME/roga-android-signing"
keyfile="$keydir/$app-release.p12"
alias_name="release"

for bin in gh keytool base64; do
  command -v "$bin" >/dev/null || { echo "Missing required program: $bin" >&2; exit 1; }
done
gh auth status >/dev/null
gh repo view "$repo" >/dev/null
mkdir -p "$keydir"
chmod 700 "$keydir"

echo "DINNER SPINNER - PERMANENT ANDROID RELEASE SIGNING"
echo "Repository: $repo"
echo "Keystore: $keyfile"
echo "Your existing app keys and separate Droid-ify repository key are NOT touched."
echo "Keep this key and its password for ALL subsequent Dinner Spinner releases."
echo

if [[ -e "$keyfile" && ! -f "$keyfile" ]]; then
  echo "Cannot use $keyfile: it exists but is not a regular file." >&2
  exit 1
fi

if [[ -f "$keyfile" ]]; then
  echo "Reusing existing Dinner Spinner signing key; it will NOT be replaced."
  read -r -s -p "Enter the EXISTING keystore password: " keypass
  echo
  [[ -n "$keypass" ]] || { echo "Password required." >&2; exit 1; }
else
  echo "IMPORTANT: If you already created an Dinner Spinner signing key elsewhere,"
  echo "do not create a new identity. Reuse your existing key instead."
  read -r -p "Type CREATE to generate a new Dinner Spinner key: " confirm
  [[ "$confirm" == "CREATE" ]] || { echo "Cancelled without changes."; exit 0; }

  read -r -s -p "Choose a new strong password (at least 16 characters): " keypass
  echo
  [[ ${#keypass} -ge 16 ]] || { echo "Password is too short." >&2; exit 1; }
  read -r -s -p "Repeat password: " confirm_pass
  echo
  [[ "$keypass" == "$confirm_pass" ]] || { echo "Passwords do not match." >&2; exit 1; }
  unset confirm_pass

  export DINNER_SPINNER_KEYPASS="$keypass"
  keytool -genkeypair -keystore "$keyfile" -storetype PKCS12 -alias "$alias_name" \
    -keyalg RSA -keysize 4096 -validity 15000 \
    -storepass:env DINNER_SPINNER_KEYPASS -keypass:env DINNER_SPINNER_KEYPASS \
    -dname "CN=Dinner Spinner Android Release, O=Roga-666, C=US" -noprompt
  chmod 600 "$keyfile"
fi

export DINNER_SPINNER_KEYPASS="$keypass"
keytool -list -keystore "$keyfile" -storetype PKCS12 \
  -storepass:env DINNER_SPINNER_KEYPASS -alias "$alias_name" >/dev/null

# Pipe secrets directly from the local machine. Never print passwords or Base64 to screen.
base64 -w0 < "$keyfile" | gh secret set ANDROID_RELEASE_KEYSTORE_BASE64 --repo "$repo"
printf '%s' "$keypass" | gh secret set ANDROID_RELEASE_STORE_PASSWORD --repo "$repo"
printf '%s' "$alias_name" | gh secret set ANDROID_RELEASE_KEY_ALIAS --repo "$repo"
printf '%s' "$keypass" | gh secret set ANDROID_RELEASE_KEY_PASSWORD --repo "$repo"

unset DINNER_SPINNER_KEYPASS keypass
echo
echo "Dinner Spinner: four repository signing secrets configured."
echo "BACK UP securely: $keyfile"
echo "Keep its password in your password manager; never store it in Git or in chat."
echo "Starting Dinner Spinner signed-release workflow..."
gradle_file="$(gh api "repos/$repo/contents/android/app/build.gradle" --jq .content | base64 --decode)"
version_code="$(sed -nE 's/^[[:space:]]*versionCode ([0-9]+).*$/\1/p' <<< "$gradle_file")"
[[ "$version_code" =~ ^[0-9]+$ ]] || { echo "Unable to determine the versionCode."; exit 1; }
tag="droidify-$version_code"
if ! gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
  gh workflow run android.yml --repo "$repo" --ref main
  echo "Waiting for the signed release (up to 20 minutes)..."
  for attempt in $(seq 1 80); do
    if gh release view "$tag" --repo "$repo" --json assets --jq '.assets[].name' 2>/dev/null | grep -Fxq "Dinner-Spinner-droidify-$version_code.apk"; then
      break
    fi
    sleep 15
  done
fi
if ! gh release view "$tag" --repo "$repo" --json assets --jq '.assets[].name' | grep -Fxq "Dinner-Spinner-droidify-$version_code.apk"; then
  echo "Release not ready; check https://github.com/$repo/actions/workflows/android.yml"
  exit 1
fi
echo "Signed release available. Refreshing the existing Droid-ify catalog..."
gh workflow run publish.yml --repo "$owner/App-Store" --ref main
echo "Publication requested. Check https://github.com/$owner/App-Store/actions/workflows/publish.yml"
echo "Once the build and deployment finish, refresh Droid-ify. Repo: https://roga-666.github.io/App-Store/repo"
