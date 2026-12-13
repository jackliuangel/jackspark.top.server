#!/usr/bin/env bash
# 生成 files.jackspark.top 的目录列表页，按创建时间(ctime)倒序排列，最新文件在最前。
set -euo pipefail

DIR="/tmp/video_download/congliulyc@gmail.com"
OUT="$DIR/index.html"
TMPD="$(mktemp -d)"
TMP="$TMPD/index.html"
ROWS="$TMPD/rows"

mkdir -p "$DIR"
cd "$DIR"

trap 'rm -rf "$TMPD"' EXIT

: > "$ROWS"
count=0
while IFS=$'\t' read -r ts name size; do
  [ -z "$name" ] && continue
  count=$((count+1))

  sz=$(awk -v n="$size" 'BEGIN{
    if (n>=1073741824) printf "%.2f GB", n/1073741824;
    else if (n>=1048576) printf "%.2f MB", n/1048576;
    else if (n>=1024) printf "%.2f KB", n/1024;
    else printf "%d B", n;
  }')

  when=$(date -d "@${ts%.*}" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || printf '%s' "$ts")

  esc=$(printf '%s' "$name" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g' -e "s/'/\&#39;/g")

  printf '    <tr><td><a href="%s">%s</a></td><td class="n">%s</td><td class="n">%s</td></tr>\n' \
    "$esc" "$esc" "$sz" "$when" >> "$ROWS"
done < <(find . -maxdepth 1 -type f ! -name 'index.html' ! -name '.*' -printf '%C@\t%f\t%s\n' | sort -rn)

{
  cat <<'HTML'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>File List · files.jackspark.top</title>
<style>
  body{font-family:-apple-system,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;margin:32px auto;max-width:960px;padding:0 16px;color:#222;}
  h1{font-size:20px;font-weight:600;}
  .meta{color:#888;font-size:13px;margin:-8px 0 16px;}
  table{width:100%;border-collapse:collapse;font-size:14px;}
  th,td{text-align:left;padding:8px 10px;border-bottom:1px solid #eee;}
  th{color:#666;font-size:12px;font-weight:500;}
  td.n{white-space:nowrap;color:#666;}
  a{color:#06c;text-decoration:none;word-break:break-all;}
  a:hover{text-decoration:underline;}
</style>
</head>
<body>
<h1>File List</h1>
<p class="meta">COUNT files</p>
<table>
<thead><tr><th>Name</th><th>Size</th><th>Created</th></tr></thead>
<tbody>
HTML
  cat "$ROWS"
  cat <<'HTML'
</tbody>
</table>
</body>
</html>
HTML
} > "$TMP"

sed -i "s/COUNT/$count/" "$TMP"
mv "$TMP" "$OUT"
