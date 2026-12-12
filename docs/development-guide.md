# 插件开发指引

**你要写的只有两样东西：`meta`（模型需要知道的）和 `run`（做什么）。**
清单、frontmatter、制品、订阅源全部自动生成。

---

## 1. 一个插件最小长什么样

`src/hello/index.js`：

```js
export const meta = {
  tool: 'hello',
  description: '把名字套进一句中文问候。需要示例输出「你好，X！」时使用。',
  parameters: {
    type: 'object',
    properties: {
      name: { type: 'string', description: '要问候的人，例如 张三' },
    },
    required: ['name'],
    additionalProperties: false,
  },
};

export function run(input, entry) {
  if (entry && entry !== meta.tool) throw new Error(`未知入口：${entry}`);
  return { text: `你好，${String(input?.name ?? '').trim() || '世界'}！` };
}
```

源码可以是多个文件，随便 `import`：构建时 esbuild 把它们打成一个 IIFE 单文件，
运行期只加载那一个文件。

---

## 2. `meta` 字段

| 字段 | 必填 | 说明 | 省略时 |
|---|---|---|---|
| `description` | ✅ | 一句话说明**什么时候该用我**，直接进模型的工具列表 | — |
| `tool` | 建议 | 工具名（模型看到的） | 目录名（`-` 转 `_`） |
| `parameters` | 建议 | JSON Schema，字段的 `description` 是写给模型看的 | `{ type: 'object', properties: {} }` |
| `title` | 可选 | 给人看的中文名 | 目录名 |
| `id` | 可选 | `命名空间/名字`，前缀必须在 `main.yaml` 的 `source.namespaces` 里 | `<第一个命名空间>/<目录名>` |
| `version` | 可选 | 语义化版本 | `main.yaml` 的 `source.version` |
| `example` | 可选 | 冒烟用例的输入 | 跳过冒烟 |
| `runtime` | 可选 | 覆盖源的运行时（`engine`/`abi`/`version`/`mediation`） | `main.yaml` 的 `source.runtime` |
| `timeout_ms` | 可选 | 单次运行上限，1000–600000 | 5000 |

`description` 要写"什么时候用"，不要写"是什么"。模型靠它决定调不调你。

`parameters` 的每个属性都写 `description`，并尽量给 `enum`、`required`——
模型填参数靠的是这些约束，不是你的代码逻辑。

---

## 3. `run(input, entry)`

- `input` 是模型填的参数，已按 `parameters` 校验过类型；**仍然要做防御性判断**
  （`Number.isFinite`、`String(...).trim()`、缺字段给默认值）。
- `entry` 是入口名，等于 `meta.tool`；只有一个入口时可以忽略，但建议保留
  `if (entry && entry !== meta.tool) throw` 这一行，将来加第二个入口不用改协议。
- 返回值会被序列化成给模型看的 JSON。**保持小**：别返回整页 HTML、别返回二进制。
- 出错就 `throw new Error('人话')`：这句话会进错误码与审计，用户看得到。

---

## 4. 沙箱里有什么、没有什么

| 有 | 没有 |
|---|---|
| `Date`、`Math`、`JSON`、`RegExp`、`Map`/`Set`、`TextEncoder` | 网络：`fetch` / `XMLHttpRequest` / `WebSocket` |
| `host.call(name, argsJson)` —— 宿主暴露的少量设备能力 | 定时器：`setTimeout` / `setInterval` |
| 纯计算的模块（bundled 进来的第三方库） | `console`、`require`、`process`、`import.meta` |
| | 文件系统、DOM、`eval` 之外的动态加载 |

所以：**抓网页、发请求这类事，插件做不到**。要这类能力，只能由客户端在
`host.call` 里提供，插件方无法自己开。

调用 `host.call` 记得自己解析 JSON：

```js
const info = JSON.parse(host.call('device_info', '{}'));
```

---

## 5. 本地怎么验

```sh
npm run check          # 构建 + 自检 + 冒烟
```

`check.mjs` 会验证：

1. `manifest.json` 的 id/版本/引擎字段合不合协议
2. `files[]` 里的 sha256/size 与磁盘字节是否一致
3. `package_sha256` 重算是否吻合
4. 制品 zip 里是否装齐了 `main.js` / `SKILL.md` / `manifest.json`
5. 订阅源清单里的 url、命名空间、大小对不对
6. 在隔离上下文（`vm`）里跑一遍 `run(meta.example)`，`host.call` 用桩

第 6 步是唯一需要你配合的：**写个 `example`**，它同时是给后来人的用法样例。

---

## 6. 版本与不可变

- 版本来自 tag（CI）或 `meta.version` / `main.yaml` 的 `source.version`。
- 同一 `(id, version)` 的内容一旦发布就锁死：改一个字节也要升版本。
- 制品字节可复现：`SOURCE_DATE_EPOCH` 固定时间戳，zip 里只写 DOS 时间、文件顺序固定。
- 撤回 = 发一个更高版本并标 `deprecated`，不要试图改老版本的内容。

---

## 7. 常见错误

| 现象 | 原因 |
|---|---|
| 构建报 `meta.description 不能空` | `meta` 里没写 `description` |
| 构建报 `id 前缀不在 source.namespaces` | 用了别人的命名空间，改 `main.yaml` 或用自己前缀 |
| 构建报 `需要 export function run` | 忘了导出 `run`，或写成了 `export default` |
| 运行时 `fetch is not defined` | 沙箱没有网络（见 §4） |
| 运行时 `host.call is not a function` | 该能力没在客户端注册，或你在 `vm` 环境里手测（用桩） |
| 模型从来不调用你的工具 | `description` 没写"什么时候用"，或 `parameters` 描述太含糊 |
| 客户端拒绝安装 | 清单签名不对 / 版本被改过 / 文件摘要不一致——看 `schemas/errors.json` 的错误码 |
