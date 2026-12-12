// 一个插件 = 这个文件里的 meta + run。别的东西都由 scripts/build.sh 生成：
// SKILL.md 的 frontmatter、manifest.json、制品 zip、订阅源清单。
//
// export const meta = {
//   id: '命名空间/名字',      // 可省，默认 <main.yaml 的第一个 namespace>/<目录名>
//   tool: '工具名',          // 可省，默认目录名
//   title: '给人看的中文名',
//   description: '一句话说明，模型靠它决定要不要调你',
//   parameters: { ... },     // JSON Schema，字段的 description 写清楚
//   version: '1.0.0',        // 可省，默认取 main.yaml 的 source.version
// };
//
// export function run(input, entry) { ... }   // entry 是 tool 名，多入口时用来分派

export const meta = {
  tool: 'hello',
  title: '示例插件',
  description: '把输入的文本套进一句问候，演示 meta 与 run 的最小写法。',
  parameters: {
    type: 'object',
    properties: {
      name: { type: 'string', description: '要问候的对象' },
      shout: { type: 'boolean', description: '是否全大写输出' },
    },
    required: ['name'],
    additionalProperties: false,
  },
  // 写了 example，npm run check 会在隔离上下文里真的跑一遍 run(example)
  example: { name: '张三', shout: true },
};

export function run(input, entry) {
  if (entry && entry !== 'hello') throw new Error(`未知入口: ${entry}`);

  const name = String(input?.name ?? '').trim() || '世界';
  const text = `你好，${name}！`;
  return { text: input?.shout ? text.toUpperCase() : text };
}
