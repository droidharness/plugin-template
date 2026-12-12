# 插件发布手册

**这份写给要发插件、或者要运营一个源的人。** 讲的是怎么把包签好名、发出去、以及出事时怎么办。

---

## 1. 源是什么

**源 = 一个签名公钥身份 + 它下面所有插件包的清单。**

```
源
├── source.json         带签名的清单（客户端只信任这里声明的东西）
└── 包
    ├── yourname/hello@0.1.0
    └── yourname/csv-lib@1.3.0
```

没有"官方内置"这个层级。官方源和你的源在协议上完全平等，唯一差别是：

1. 官方源的公钥指纹编在客户端的 APK 里（作为自举锚点）
2. 官方源默认勾选订阅

其他都一样：要从"添加源"里装上，要用户信任，可以被删掉。

---

## 2. 建源

### 2.1 生成密钥

用 ED25519。私钥**离线保存**，进了 CI 就等于把源交给了 CI 的运维。

```sh
# 生成
openssl genpkey -algorithm ed25519 -out source-private.pem
openssl pkey -in source-private.pem -pubout -out source-public.pem

# 算指纹（对外公示用）
openssl pkey -pubin -in source-public.pem -outform DER | sha256sum
```

### 2.2 `source.json`

```json
{
  "source_id": "youralias",
  "source_name": "你的插件源",
  "source_desc": "一句话介绍",
  "source_version": "2026.12.1",
  "updated_at": "2026-12-10T09:00:00Z",
  "signature_algorithm": "ed25519",
  "public_key": "base64…",
  "key_fingerprint": "sha256:…",
  "namespaces": ["youralias"],
  "runtime": {
    "min_client": "1.0.0",
    "engines": [
      { "name": "quickjs", "abi": 1, "version": ">=0.10.1", "mediation": "in-process" }
    ]
  },
  "skills": [ …包条目… ],
  "revoked_keys": []
}
```

字段的机器可读定义在 `https://github.com/droidharness/android/blob/main/docs/schemas/source.schema.json`。这份 JSON 由构
建生成，你手写的是它的 YAML 形态 `main.yaml`（`source:` 段手写，`skills:` 段构建
回写）。官方源与模板仓库的 `scripts/build.mjs` 都按同一套规则生成。

| 字段 | 规则 |
|---|---|
| `source_id` | 全局唯一，绑定公钥。换公钥 = 换源，除非走 §6 的轮换 |
| `updated_at` | **RFC 3339 UTC**，不接受本地时区 |
| `key_fingerprint` | 公钥 DER 的 SHA-256，十六进制，供用户核对 |
| `runtime.engines[]` | 本源全部包共同要求的运行时。引擎是可执行内容，**只能随客户端发
布**，这里只声明需求，不提供下载 |
| `runtime.engines[].mediation` | `in-process` 表示引擎编在客户端进程里（没有 seccomp 
/ Landlock 那层），审计与界面必须如实标注 |
| `skills[].url` | 制品 zip 的绝对地址；`main.yaml` 的 `source.base_url` 是放 zip 的目录
（GitHub Releases 就写 `.../releases/download/<tag>`） |
| `namespaces` | 你声明拥有的 `id` 前缀。客户端校验每个包的 `id` 前缀是否在此列表内，否则 `E_NAMESPACE_VIOLATION` |
| `revoked_keys` | 被吊销的公钥指纹，客户端拒绝这些密钥签发的任何包 |

### 2.3 签名（唯一正确的做法）

**对规范化字节签名，不对 JSON / YAML 原文签名。**

```sh
# 1. 去掉 signature 字段，其余字段按 RFC 8785 (JSON Canonicalization Scheme) 序列化
# 2. 把规范化后的字节原文存成 payload.bin
# 3. 签名
openssl pkeyutl -sign -inkey source-private.pem -rawin -in payload.bin -out sig.bin
base64 -w0 sig.bin
```

客户端会用同一套规范化算法重算后验签。**用 YAML 原文签名的方案一律不行**：缩进、键序、注释任何变动都会让验签失败。

签名字段放在清单顶层：

```json
"signed": { "algorithm": "ed25519", "signature": "base64…" }
```

`scripts/build.sh` 已经做了这套（node 内置 ed25519，不需要 openssl）：给
`SOURCE_KEY=<私钥.pem>` 就产出签名的 `dist/source.json`，并把公钥写成
`dist/source-public.pem` 供公示。上面的 openssl 步骤是等价的手工做法，用来核对。

### 2.4 订阅地址：清单用 `latest`，包用 tag

给用户的地址是**清单**的地址：

```
https://github.com/<owner>/<repo>/releases/latest/download/source.json
```

`latest` 是稳定别名，总指向最新的正式 Release。清单会随发布变化（加包、升版本、
吊销），用 `latest` 是对的。

**包地址必须钉住 tag**：

```
https://github.com/<owner>/<repo>/releases/download/<tag>/<ns>-<名字>-<版本>.zip
```

因为 §3.3 的版本不可变：同一 `(id, version)` 的内容必须永远一样。如果包也走
`latest`，同一个版本号在不同时间可能取到不同字节，客户端会判成"同版本被换过"，把
整个源标风险。

想冻结一个源，订阅 `releases/download/<tag>/source.json`。自定义托管时用
`SOURCE_SUBSCRIBE_URL` 与 `SOURCE_BASE_URL` 分别指定清单与包的地址。

---

## 3. 发布一个包

### 3.1 包条目

```json
{
  "id": "youralias/hello",
  "version": "0.1.0",
  "name": "你好插件",
  "kind": "plugin",
  "packaging": "bundle",
  "engine": { "name": "quickjs", "version": ">=0.3", "abi": 1, "features": [] },
  "package_sha256": "…",
  "min_client": "1.0.0",
  "files": [{ "path": "main.js", "sha256": "…", "size": 123 }],
  "url": "https://your.host/pkgs/youralias/hello/0.1.0.zip"
}
```

### 3.2 `package_sha256` 怎么算

对**规范化后的 manifest（不含 `package_sha256` 自身）+ 排序后的 files 列表**做摘要。这样客户端能判断"我拿到的东西是不是这个版本应该有的东西"。

### 3.3 版本不可变

**同一 `(id, version)` 的内容一旦被客户端见过就锁死。**

- 改一个字节也必须升版本号
- 想撤回就发一个更老的版本？做不到——客户端会记住见过的摘要
- 二次下发同版本但摘要不同 → 客户端拒绝安装，并标记**整个源有风险**

这条不是建议，是客户端的硬行为。发版前先在本地跑一遍 `sha256` 核对。

### 3.4 `min_client`

写了 `engine.version: ">=22"` 的包，实际语义是“需要某个版本以上的客户端”。把它显式写成 `min_client` 让用户能看懂，客户端展示“需要 XX 版及以上”。

### 3.5 源能发什么、不能发什么

| 内容 | 能否由源分发 | 理由 |
|---|---|---|
| JS / TS 产物 | ✅ | 数据，引擎读取 |
| `.wasm` 模块 | ✅ | 数据，引擎校验后实例化 |
| 数据集 / 模型 / 资源 | ✅ | 数据 |
| 原生 `.so` / ELF / 可执行脚本 | ❌ | 可执行内容只能随 APK（`constraints.md` §2） |
| 引擎本身（新的 JS 运行时等） | ❌ | 同上，不属于源的管辖范围 |

包里的 `files` 会被逐项校验 `sha256`，但**安装流程不会执行任何东西**：没有 `postinstall`。写一个 `setup.sh` 也只会作为普通文件落盘，永远不会被跑。

---

## 4. 公钥与指纹

### 4.1 首次信任（TOFU）

用户第一次添加你的源时，客户端会展示：

```
源：你的插件源 (youralias)
公钥指纹：sha256:abcd1234ef567890…     ← 完整显示
```

用户确认后才落库。你必须**在官网/发布页/仓库 README 上公示同一个指纹**，否则用户没法核对，TOFU 就退化成"随便点确定"。

### 4.2 指纹变了会怎样

**红色阻断，没有"忽略一次"。** 客户端会展示新旧两个指纹，只提供"核对后手动替换"。

如果你的源换了公钥而没有走轮换流程，用户的客户端会全部卡在这里——所以**永远走 §6 的轮换**。

### 4.3 公示建议

- README 顶部一个独立小节，写全指纹，不要只写前 8 位
- 指纹变了就在变更日志里写清楚原因和新的指纹
- 有条件的话同时发到至少两个带外渠道（仓库 + 网站/社媒），任何单一渠道被打穿的代价就低了

---

## 5. 发布 library 包

```json
{
  "id": "youralias/csv-lib",
  "kind": "library",
  "packaging": "flat",
  "version": "1.3.0",
  "provides": ["csv"]
}
```

规则：

1. **必须 `flat`**。`bundle` 的产物字节每次不同，内容去重失效，library 的意义就没了
2. **单一版本**：客户端同一时刻只装一个版本，取所有需求的最大下界
3. **不做传递依赖**：它自己需要的库必须已经打进它自己的包，不指望客户端去解析
4. **不跑生命周期脚本**：没有 `postinstall`，就是静态文件
5. **`requires` 写清晰的范围**：`^1.3` 是承诺，不是建议。你发 2.0 时如果破坏兼容，所有写 `^1` 的用户会停在 1.x，这是正常且应该的
6. **`engine.features` 会冒泡**：library 声明的 features 会出现在依赖它的插件的安装页，写多了会让别人装不上，只写真正需要的

什么时候该发 library 而不是让别人 bundle 一份：包体 > 1 MB、多个插件要交换数据且行为必须一致、需要快速修安全漏洞。

---

## 6. 密钥轮换

换公钥时**必须用旧私钥签名一个 transition 记录**，否则客户端视为换源：

```json
"key_transition": {
  "from_fingerprint": "sha256:old…",
  "to_public_key": "base64…",
  "to_fingerprint": "sha256:new…",
  "effective_at": "2027-01-01T00:00:00Z",
  "signature": "旧私钥对以上字段规范化后的签名"
}
```

规则：

- **一次一跳**：不能从 A 直接跳到 C，中间必须有 B
- **可回溯**：客户端会校验整条链，任何一环缺签名就拒绝
- **有过渡期**：`effective_at` 之前用旧密钥，之后用新密钥；过渡期内两者都要能验
- **没有 transition 的换钥 = 换源**：用户必须重新信任，指纹会红

---

## 7. 吊销

| 场景 | 做法 |
|---|---|
| 私钥泄露 | 立刻把该指纹写进 `revoked_keys`，**用另一把仍受信任的密钥签这份清单**；同时公示，让用户知道该换源 |
| 某个包有严重问题 | 从 `skills` 里删掉该条目，并发布一个 `deprecated` 标记的新版本；**不要试图改老版本的内容**（同版本不可变） |
| 整个源不想维护了 | 在 README 上明说，把清单里所有包标 `deprecated`。不要直接删域名，客户端只会看到拉取失败 |

吊销后已安装的包怎么办：客户端会拒绝**再运行**由被吊销密钥签发的包，并在历史里标出。用户能卸载，但不会被静默清掉。

---

## 8. 打包检查清单

发版前逐条过：

- [ ] 版本号已升，且符合语义化版本
- [ ] 每个 `files` 项的 `sha256` 与实际文件一致
- [ ] `package_sha256` 按 §3.2 的算法算过
- [ ] `id` 前缀在源的 `namespaces` 里
- [ ] `capabilities` 每项都写了 `reason`，且 `scope` 收窄到具体域名/路径
- [ ] `engine.features` 只列你真正用到的
- [ ] `engine.name: wasm` 时 `entry` 指向 `.wasm`，且导入只用了 `development-guide.md` §3.2 里列的 `host.*`
- [ ] `packaging` 选对了（大数据集用 `flat` 或 library）
- [ ] `vendor_lock` 与包内实际依赖一致
- [ ] 在最老的支持客户端版本上跑过
- [ ] 在 QuickJS / Node / WASM 三个引擎上都跑过（WASM 包只需 wasm 引擎）
- [ ] 包里没有任何需要被“执行”的文件（没有原生二进制、没有 shell 脚本）
- [ ] `source.json` 已按 RFC 8785 重新签名，`updated_at` 是 UTC
- [ ] 公钥指纹在公示渠道上与实际一致

---

## 9. 常见发布错误

| 客户端报错 | 实际原因 |
|---|---|
| `E_SIGNATURE_INVALID` | 签名用了 YAML/JSON 原文而不是规范化字节；或签名后改了任何字段 |
| `E_FINGERPRINT_CHANGED` | 换了公钥但没走 `key_transition` |
| `E_VERSION_IMMUTABLE` | 同版本号下改了内容 |
| `E_NAMESPACE_VIOLATION` | `id` 前缀不在 `namespaces` 里，或包含了保留前缀（官方命名空间） |
| `E_VENDOR_LOCK_INVALID` | `vendor_lock` 与 `files` 的哈希对不上 |
| `E_KEY_REVOKED` | 你用的密钥已在 `revoked_keys` 里（可能是你自己吊销后忘了换） |
| `E_ENGINE_UNAVAILABLE` | `engine.name` 拼错，或你要求了用户客户端没编入的引擎 |
| `E_WASM_INVALID` | `entry` 不是 `.wasm`，或模块导入与 `development-guide.md` §3.2 的约定不符（如导入了 `path_open`） |
| `E_TOOL_UNAVAILABLE` | `tool.exec` 的 scope 里写了客户端注册表里没有的工具 id |

---

## 10. 生态礼貌

不是硬规定，但决定你的源会不会被推荐：

1. **别抢命名空间**。官方前缀保留，其它前缀按"先发布先得"处理，但抢占他人品牌词会被人身攻击
2. **给 `reason` 写人话**。用户看到的每一句话都代表这个生态的观感
3. **范围要窄**。要 `net.http` 就写具体域名，不要写 `*`
4. **别让用户装一个只用一次的东西**。插件应该解决反复出现的问题
5. **升版本要说明白**。破坏兼容时在 `changelog` 里写清改了什么、用户要做什么
