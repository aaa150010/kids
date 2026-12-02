#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$project_root"

if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  bash scripts/native/build-android.sh
fi

release_dir="$project_root/build/native-release"
if [[ ! -f "$release_dir/latest.json" || ! -f "$release_dir/latest.sig" || ! -f "$release_dir/index.html" || ! -f "$release_dir/app-icon.png" ]]; then
  echo "缺少构建产物，请先运行 scripts/native/build-android.sh。" >&2
  exit 1
fi

version="$(node -e "console.log(require('./apps/android/version.json').versionName)")"
code="$(node -e "console.log(require('./apps/android/version.json').versionCode)")"
apk_name="$(node -e "console.log(require('./build/native-release/latest.json').apk.url)")"
content_name="$(node -e "console.log(require('./build/native-release/latest.json').content.url)")"
apk_sha="$(node -e "console.log(require('./build/native-release/latest.json').apk.sha256)")"
content_sha="$(node -e "console.log(require('./build/native-release/latest.json').content.sha256)")"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
remote_root="/opt/kids-playground/dist/play-app"

remote_stage="/opt/kids-playground/.native-upload-${code}-${stamp}"

ssh aliyun "set -eu
mkdir -p '$remote_root'
mkdir -p '$remote_stage' '$remote_root/releases/${code}'"

cleanup_upload() {
  ssh aliyun "rm -rf '$remote_stage'" || true
}
trap cleanup_upload EXIT

upload_files=(app-icon.png latest.json latest.sig index.html)
for artifact in "$apk_name" "$content_name"; do
  if [[ "$artifact" == "$apk_name" ]]; then
    digest="$apk_sha"
  else
    digest="$content_sha"
  fi
  # Versioned artifacts are immutable. Reuse a matching server copy without uploading it.
  if ssh aliyun "set -eu
if [ ! -f '$remote_root/$artifact' ]; then exit 3; fi
printf '%s  %s\\n' '$digest' '$remote_root/$artifact' | sha256sum -c -"; then
    ssh aliyun "ln '$remote_root/$artifact' '$remote_stage/$artifact'"
  else
    status=$?
    if [[ "$status" -ne 3 ]]; then
      echo "服务器已有文件校验失败，停止发布：$artifact" >&2
      exit "$status"
    fi
    upload_files+=("$artifact")
  fi
done

COPYFILE_DISABLE=1 tar --no-xattrs -czf - -C "$release_dir" "${upload_files[@]}" |
  ssh aliyun "tar -xzf - -C '$remote_stage'"

ssh aliyun "set -eu
printf '%s  %s\\n' '$apk_sha' '$remote_stage/$apk_name' '$content_sha' '$remote_stage/$content_name' | sha256sum -c -
for artifact in '$apk_name' '$content_name' app-icon.png latest.json latest.sig index.html; do
  ln -f '$remote_stage/'\"\$artifact\" '$remote_root/releases/${code}/'\"\$artifact\"
done
for artifact in '$apk_name' '$content_name' app-icon.png latest.sig latest.json; do
  if [ '$remote_stage/'\"\$artifact\" -ef '$remote_root/'\"\$artifact\" ]; then
    rm '$remote_stage/'\"\$artifact\"
  else
    mv -f '$remote_stage/'\"\$artifact\" '$remote_root/'\"\$artifact\"
  fi
done
ln -sfn '$apk_name' '$remote_root/.latest.apk.next'
mv -Tf '$remote_root/.latest.apk.next' '$remote_root/latest.apk'"

ssh aliyun "set -eu
cp -a /opt/note-caddy/Caddyfile /opt/note-caddy/Caddyfile.download-${stamp}.bak
python3 - /opt/note-caddy/Caddyfile" < "$project_root/scripts/native/patch-caddy.py"

ssh aliyun "set -eu
docker exec note-ledger-caddy caddy validate --config /etc/caddy/Caddyfile
docker exec note-ledger-caddy caddy reload --config /etc/caddy/Caddyfile
if [ -d /opt/kids-playground/dist/play ]; then
  mv /opt/kids-playground/dist/play '/opt/kids-playground/backups/play-web-${stamp}'
fi
test -f '$remote_root/index.html'
test -L '$remote_root/latest.apk'"

# Publish the page only after its APK, content and update manifest are complete.
ssh aliyun "set -eu
mv -Tf '$remote_stage/index.html' '$remote_root/index.html'
rmdir '$remote_stage'"
trap - EXIT

public_base="https://lynote.xyz/play-app"
verify_dir="$(mktemp -d "${TMPDIR:-/tmp}/kids-playground-public.XXXXXX")"
trap 'rm -rf "$verify_dir"' EXIT
curl --fail --silent --show-error --location "$public_base/latest.json" -o "$verify_dir/latest.json"
curl --fail --silent --show-error --location "$public_base/latest.sig" -o "$verify_dir/latest.sig"
node - "$verify_dir/latest.json" "$verify_dir/latest.sig" "$project_root/apps/android/trust/update_public_key.pem" "$code" "$apk_name" "$content_name" <<'NODE'
const fs = require('fs');
const crypto = require('crypto');
const [path, sigPath, keyPath, code, apkName, contentName] = process.argv.slice(2);
const payload = JSON.parse(fs.readFileSync(path, 'utf8'));
const payloadBytes = fs.readFileSync(path);
const signature = Buffer.from(fs.readFileSync(sigPath, 'utf8').trim(), 'base64');
const publicKey = fs.readFileSync(keyPath, 'utf8');
if (!crypto.verify('sha256', payloadBytes, publicKey, signature)) throw new Error('公网 latest.json 签名无效');
if (Number(payload?.apk?.versionCode) !== Number(code)) throw new Error('公网 latest.json 的 APK 版本不正确');
if (String(payload?.apk?.url) !== String(apkName)) throw new Error('公网 latest.json 的 APK 文件名不正确');
if (String(payload?.content?.url) !== String(contentName)) throw new Error('公网 latest.json 的内容包文件名不正确');
NODE
curl --fail --silent --show-error --location "$public_base/$apk_name" -o "$verify_dir/$apk_name"
curl --fail --silent --show-error --location "$public_base/$content_name" -o "$verify_dir/$content_name"
printf '%s  %s\n' "$apk_sha" "$verify_dir/$apk_name" | sha256sum -c -
printf '%s  %s\n' "$content_sha" "$verify_dir/$content_name" | sha256sum -c -
node - "$verify_dir/latest.json" "$verify_dir/$content_name" <<'NODE'
const fs = require('fs');
const crypto = require('crypto');
const zlib = require('zlib');
const [manifestPath, contentPath] = process.argv.slice(2);
const content = JSON.parse(fs.readFileSync(manifestPath, 'utf8')).content;
const downloaded = fs.readFileSync(contentPath);
const pack = content.compression === 'gzip' ? zlib.gunzipSync(downloaded) : downloaded;
const sha256 = crypto.createHash('sha256').update(pack).digest('hex');
if (sha256 !== content.pckSha256) throw new Error('公网内容包解压后的 SHA-256 不正确');
if (pack.length !== Number(content.pckSize)) throw new Error('公网内容包解压后的大小不正确');
NODE
curl --fail --silent --show-error --location "$public_base/" -o "$verify_dir/index.html"
test -s "$verify_dir/index.html"

# The public release is fully verified. Keep only the current package set, both
# locally and on the server, so old APK/content artifacts cannot accumulate.
for artifact in \
  "$release_dir"/*.apk \
  "$release_dir"/content-*.pck \
  "$release_dir"/content-*.pck.gz; do
  [[ -e "$artifact" ]] || continue
  name="$(basename "$artifact")"
  if [[ "$name" != "$apk_name" && "$name" != "$content_name" ]]; then
    rm -f "$artifact"
  fi
done
ssh aliyun "set -eu
find '$remote_root' -maxdepth 1 -type f \\( -name 'kids-playground-*.apk' -o -name 'content-*.pck' -o -name 'content-*.pck.gz' \\) ! -name '$apk_name' ! -name '$content_name' -delete
find '$remote_root/releases' -mindepth 1 -maxdepth 1 -type d ! -name '$code' -exec rm -rf {} +
rm -rf /opt/kids-playground/backups/play-app-*"

printf '\nAPK 下载页：https://lynote.xyz/play-app/\n'
printf '旧网页入口：https://lynote.xyz/play/（自动跳转到下载页）\n'
printf '固定 APK 链接：https://lynote.xyz/play-app/latest.apk\n'
printf '版本：%s (%s)\n' "$version" "$code"
printf '旧包清理：本地和云端只保留当前 APK 与内容包\n'
