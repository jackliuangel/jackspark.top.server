---
name: remind-me
description: >-
  给船长创建 iCloud 提醒事项（Reminders），默认存入「24小时内自力完成🕙」列表。
  Use when the captain says "提醒我…", "remind me…", "帮我加个提醒", "记一下要我…" or otherwise
  asks to be reminded of something later.
user-invocable: true
metadata:
  internal: true
---

# remind-me

船长说"提醒我 XXX"时，用这个流程往 iCloud 提醒事项里加一条。**只能新增**（脚本不含删除能力）。

## 命令

```bash
/home/ubuntu/.local/venvs/icloud/bin/python \
  /home/ubuntu/jackspark.top.server/notes/create_reminder.py "提醒内容" \
  [--due "YYYY-MM-DD HH:MM"] [--notes "备注"] [--priority 1] [--flagged]
```

- **默认列表**：「24小时内自力完成🕙」（无需指定；`--list` 可覆盖）
  - 列表名容错：脚本会做精确 → 去 emoji/空格归一化 → "24小时内"前缀 三级匹配，
    所以写「24小时内自立完成」这种近似名也能命中
- `--due` 格式：`2026-09-18 09:00`、`2026-09-18 09:00:00`、`2026-09-18`
- `--priority`：1=高 5=中 9=低（0=无）；`--flagged` 加旗标
- 成功输出：`OK created reminder id=Reminder/... list=... title=...`

## 用法示例

| 船长说 | 执行 |
|---|---|
| "提醒我明天接妈妈回家" | `create_reminder.py "接妈妈回家" --due "<明天日期> 18:00"` |
| "提醒我周五交房租" | `create_reminder.py "交房租" --due "<本周五> 09:00"` |
| "加个提醒：买牛奶" | `create_reminder.py "买牛奶"` |

时间表达（明天/周五/今晚）先换算成具体日期时间再传 `--due`；没有明确时间就不传（无到期日）。

## 认证前提

沿用 `~/.config/icloud_upload.conf` + `~/.config/icloud_upload_session` 会话；
过期时先用 `notes/login_2fa.py` 完成同进程 2FA（只发一条短信），再执行本命令。
pyicloud 需 ≥ 2.7.0。

## 排障与验证

- 回读验证：`api.reminders.get("<reminder id>")`（id 由上一步输出）
- 列列表：`api.reminders.lists()`（字段是 `title`，不是 `name`）
- 为什么 Reminders 可以而 Notes 不行：pyicloud 的 Reminders 有完整写入实现
  （`RemindersService.create()`，含 CRDT 处理），Notes 是只读的（写出来会被回收）。

## 边界

- **只能新增**：删除/修改/标记完成不在本 skill 范围；船长要求时再单独确认。
