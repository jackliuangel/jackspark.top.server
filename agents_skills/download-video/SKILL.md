---
name: download-video
description: >-
  Downloads YouTube and Bilibili videos by running the local server-mode download script video_download_pro.sh.
  Use when the user provides a YouTube, youtu.be, bilibili.com, or b23.tv video URL and asks to download, save, or fetch the video.
user-invocable: true
metadata:
  internal: true
---

# download-video

Download a YouTube or Bilibili video by running the local download script in server mode.
Never call a cloud, LLM, or third-party video-download API for this: the script does the whole download locally, so no external content-moderation error can occur.

## Script and mode

The script is at `/home/ubuntu/jackspark.top.server/ytdl/video_download_pro.sh`.
`/home/ubuntu/ytdl` is a symlink to that directory, so the script is also reachable as `/home/ubuntu/ytdl/video_download_pro.sh`.
Always pass `server` as the fourth argument to force server mode.
Never pass `local`: local mode targets iCloud Drive paths and script-directory cookies, which is wrong on this server.

## Command

```bash
/home/ubuntu/jackspark.top.server/ytdl/video_download_pro.sh "<URL>" [quality] [silent|progress] server
```

- `<URL>` (required): the YouTube or Bilibili video URL.
- `quality` (optional): `1`/`360p`, `2`/`720p`, `3`/`1080p`, `4`/`4k` (aliased to 1080p), or `history` for a YouTube watch-history update without downloading.
- `silent|progress` (optional, Bilibili only): `silent` hides progress (default), `progress` shows it.
- `server` (always): the fourth argument, forcing server mode.

## Workflow

1. Extract the video URL from the request, preferring a full `http(s)://` URL.
2. Detect the platform: URLs containing `youtu` are YouTube; URLs containing `bilibili.com` or `b23.tv` are Bilibili.
3. Choose the quality the user asked for, or omit it for the default.
   The default is **H.264 (avc1) capped at 1080p with AAC audio**, because the iPhone's built-in Quick Look/QuickTime player renders embedded subtitles as boxes (tofu) on AV1 files; H.264 renders them correctly. Never raise the cap above 1080p unless the captain explicitly asks.
4. Run the command above with `server` as the fourth argument.
5. Report the result from the script's output, never from guessing.

## Output

On success the script prints one JSON object with exactly two fields: `title` and `download_link`, for example:
```json
{
  "title": "Me at the zoo",
  "download_link": "https://files.jackspark.top/Me_at_the_zoo_1080p_20260922_123058.mp4"
}
```
Bilibili results also include an `uploader` field.
Relay the `title` and the full `download_link` URL to the user.

On failure the script prints `ERROR:` lines and exits non-zero.
Read the matching log under `/tmp/video_download/` (`youtube_download.log` or `bilibili_download.log`) for the concrete cause, and report the real reason (missing cookies, private or restricted video, network issue, invalid URL) instead of claiming success.

## Post-download Reminder

The reminder step is **off by default** since 2026-12-03 at the captain's request, because the iCloud session expired and every download ended with a failing reminder.
Do not turn it back on unprompted: it needs a fresh `notes/login_2fa.py` SMS login first.
When a reminder is wanted, re-enable it with `ENABLE_REMINDER=1` on the script command; the script then calls `notes/create_reminder.py` through the icloud venv python and defaults to the list `24小时内自力完成🕙`.
This is best-effort: a reminder failure never affects the download result.
`SKIP_REMINDER=1` still suppresses it, and the test suite exports that so tests never touch the list.
In async mode the background job creates the reminder only after the file download actually finishes.

## Server-mode facts

- Work, log, and download base directory: `/tmp/video_download`.
- Download directory: `/tmp/video_download/congliulyc@gmail.com`.
- Cookies: `/home/ubuntu/ytdl/cookies-youtube.txt` for YouTube, `/home/ubuntu/ytdl/cookies-bilibili.txt` for Bilibili.
- Downloaded files are served at `https://files.jackspark.top/<FILE_NAME>` (mTLS protected; the files. subdomain requires the captain's client certificate).
- The script also attempts an iCloud upload through its companion script; that is best-effort and does not affect the download result.

## Platform notes

- YouTube downloads require the cookies file; the script also tries to generate a PO token via `get_po_token.py`.
- Bilibili defaults to silent mode and warns but continues when its cookies file is missing.
- `history` quality marks a YouTube video watched without downloading anything.
