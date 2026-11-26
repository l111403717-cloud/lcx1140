#!/usr/bin/env bash
set -euo pipefail

H="$(cd "$(dirname "$0")" && pwd)"

link(){
  mkdir -p "$(dirname "$2")"
  if [ -e "$2" ] && [ ! -L "$2" ]; then
    echo "备份已有非链接目标: $2 -> $2.pre-harness"
    mv "$2" "$2.pre-harness"
  fi
  ln -sfn "$1" "$2"
  echo "软链接: $2 -> $1"
}

merge_agy_hooks(){
  local src="$1"
  local dst="$2"
  mkdir -p "$(dirname "$dst")"
  python3 -c '
import json, pathlib, sys
src_path, dst_path, repo_root = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
src_data = json.loads(src_path.read_text(encoding="utf-8"))
guard = src_data.get("harness-guard", {})
for event_entries in guard.values():
    if isinstance(event_entries, list):
        for entry in event_entries:
            if isinstance(entry, dict) and isinstance(entry.get("command"), str):
                entry["command"] = entry["command"].replace("~/ai-harness/bin/hx", f"{repo_root}/bin/hx")
            if isinstance(entry, dict) and isinstance(entry.get("hooks"), list):
                for h in entry["hooks"]:
                    if isinstance(h, dict) and isinstance(h.get("command"), str):
                        h["command"] = h["command"].replace("~/ai-harness/bin/hx", f"{repo_root}/bin/hx")
existing = {}
if dst_path.exists() or dst_path.is_symlink():
    try:
        loaded = json.loads(dst_path.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            existing = loaded
    except Exception:
        pass
    if dst_path.is_symlink():
        dst_path.unlink()
existing["harness-guard"] = guard
dst_path.write_text(json.dumps(existing, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
' "$src" "$dst" "$H"
  echo "已安全合并 Antigravity 钩子（保留既有项）: $dst"
}

inject(){
  local f="$1"
  touch "$f"
  local tmp
  tmp=$(mktemp)
  python3 -c '
import sys, re
c = open(sys.argv[1]).read()
cleaned = re.sub(r"\n*<!-- HARNESS-GATE BEGIN[\s\S]*?<!-- HARNESS-GATE END -->", "", c).rstrip()
print(cleaned)
' "$f" > "$tmp"
  {
    cat "$tmp"
    echo ""
    echo ""
    cat "$H/gate/micro-gate.md"
  } > "$f"
  rm -f "$tmp"
  echo "门禁微契约已注入: $f"
}

echo "=== 开始安装 Harness 全局集成 ==="

# 1. 链接 Skill 目录
link "$H/skill/harness-architect" "$HOME/.codex/skills/harness-architect"
link "$H/skill/harness-architect" "$HOME/.gemini/config/skills/harness-architect"
link "$H/skill/map" "$HOME/.codex/skills/map"
link "$H/skill/map" "$HOME/.gemini/config/skills/map"

# 2. 链接 Codex 裁判代理并安全合并 Antigravity 钩子（避免覆盖 fix-memory-auto 等既有钩子）
link "$H/adapters/codex/agents/harness-verifier.toml" "$HOME/.codex/agents/harness-verifier.toml"
merge_agy_hooks "$H/adapters/agy/hooks.json" "$HOME/.gemini/config/hooks.json"

# 3. 链接 hx 可执行脚本到用户 PATH
mkdir -p "$HOME/.local/bin"
ln -sfn "$H/bin/hx" "$HOME/.local/bin/hx"
link "$H/bin/hx.py" "$HOME/.local/bin/hx.py"
echo "已链接 hx 到 $HOME/.local/bin/hx"
if [ -w /usr/local/bin ]; then
  link "$H/bin/hx" /usr/local/bin/hx
  link "$H/bin/hx.py" /usr/local/bin/hx.py
fi

# 4. 注入全局微契约（保留用户原有其他规则，去除累积空行）
inject "$HOME/.codex/AGENTS.md"
inject "$HOME/.gemini/GEMINI.md"

# 5. 配置全局 gitignore，防止 .harness 污染项目代码
GI="${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore"
mkdir -p "$(dirname "$GI")"
touch "$GI"
if ! grep -qx '\.harness/' "$GI" 2>/dev/null; then
  echo '.harness/' >> "$GI"
  echo "已将 .harness/ 写入全局 gitignore ($GI)"
fi
git config --global core.excludesfile "$GI" 2>/dev/null || true

echo "=== Harness 全局集成安装完成 ==="
