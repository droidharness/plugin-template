#!/usr/bin/env bash
# 新建一个插件骨架：scripts/new-plugin.sh my-tool
#
# 只生成两个文件：src/<名字>/index.js（你要写的）和 src/<名字>/SKILL.md（可选的说明）。
# 清单、manifest、制品全部由 scripts/build.sh 生成。
set -euo pipefail
cd "$(dirname "$0")/.."

name="${1:-}"
if [ -z "$name" ]; then
  echo "用法：scripts/new-plugin.sh <目录名>" >&2
  echo "  目录名就插件名：小写字母、数字、短横线" >&2
  exit 2
fi
case "$name" in
  *[!a-z0-9-]* | [!a-z]*)
    echo "目录名只用小写字母、数字、短横线，且以字母开头：$name" >&2
    exit 2
    ;;
esac

dir="src/$name"
if [ -e "$dir" ]; then
  echo "$dir 已存在" >&2
  exit 1
fi
mkdir -p "$dir"

cat >"$dir/index.js" <<JS
// $name：写 meta（模型需要知道的）和 run（做什么）。

export const meta = {
  tool: '$(printf '%s' "$name" | tr '-' '_')',
  description: '一句话说明：什么时候该调用我。',
  parameters: {
    type: 'object',
    properties: {
      text: { type: 'string', description: '要处理的文本' },
    },
    required: ['text'],
    additionalProperties: false,
  },
  // example: { text: '样例' },   // 写了就会在 npm run check 里冒烟
};

export function run(input, entry) {
  if (entry && entry !== meta.tool) throw new Error(\`未知入口：\${entry}\`);
  const text = String(input?.text ?? '');
  return { result: text };
}
JS

cat >"$dir/SKILL.md" <<MD
# $name

一两句话说清楚这个插件做什么、什么时候用。

返回 \`{ result }\`。
MD

echo "建好 $dir"
echo "下一步：改 index.js 的 meta 与 run，然后 npm run build（或 npm run check）"
