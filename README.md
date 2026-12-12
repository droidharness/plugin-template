# DroidHarness 插件源模板

**你只写插件代码和参数说明，别的都自动生成**：SKILL.md 的 frontmatter、
`manifest.json`、单文件制品、订阅源清单、签名。

```
src/<插件名>/index.js   ← 你写：meta（工具名/说明/参数 schema）+ run
src/<插件名>/SKILL.md   ← 可选：给人看的用法说明
main.yaml               ← 你写一次：这个源是谁、叫什么、用哪个命名空间
```

其余全是 `npm run build` 的产物，不要手改。

---

## 30 秒上手

```sh
npm ci
npm run new my-tool     # 可选：生成一个插件骨架
npm run check           # 构建 + 自检（清单、sha256、制品、冒烟）
```

构建完看 `dist/`：

| 路径 | 是什么 |
|---|---|
| `dist/<插件名>/main.js` | esbuild 打成的单文件脚本（源码可以多文件、可以用 import） |
| `dist/<插件名>/SKILL.md` | 自动注入 frontmatter 的说明（客户端靠它拿 id/入口/参数） |
| `dist/<插件名>/manifest.json` | 这个包的 manifest，`files` 带 sha256，含 `package_sha256` |
| `dist/artifacts/<ns>-<插件名>-<版本>.zip` | **一个插件一个制品**：`main.js` + `SKILL.md` + `manifest.json` |
| `dist/source.json.unsigned` | 订阅源清单（未签名） |
| `dist/source.json` | 给了 `SOURCE_KEY` 才是签名版，客户端订阅的是它 |
| `dist/source-public.pem` | 公示用公钥 |

`main.yaml` 的 `skills:` 段也会被回写（源配置那一段和注释原样保留）。

---

## 发布

打 tag 就走 `.github/workflows/release.yml`：

```sh
# 一次性：生成签名密钥，私钥离线保存，只放进 GitHub Secret
openssl genpkey -algorithm ed25519 -out source-private.pem
openssl pkey -in source-private.pem -pubout -out dist/source-public.pem 2>/dev/null || true
cat source-private.pem       # 整段贴进 Settings → Secrets → SOURCE_KEY_PEM

git tag v0.1.0 && git push origin v0.1.0
```

tag 决定版本号，提交时间决定时间戳，所以同样的代码打出来的制品字节一致——
协议要求同一 `(id, version)` 内容不可变，字节飘一次整个源会被标风险。

本地发一次（制品地址不用填，打了 tag 就自动指向这次 Release 的资产地址）：

```sh
SOURCE_KEY=./source-private.pem npm run build
```

把 `dist/artifacts/*.zip`、`dist/source.json`、`dist/source-public.pem` 传到清单里 url
指向的位置即可。用户订阅时核对的就是 `source.json` 里的
`key_fingerprint`（= 公钥 DER 的 SHA-256）。

### 订阅地址

给用户的地址是**清单**的地址，不是包的地址：

```
https://github.com/<owner>/<repo>/releases/latest/download/source.json
```

`latest` 是 GitHub 的稳定别名，永远指向最新的正式 Release。清单本来就是会变的（加包、
升版本），所以这里用 `latest` 没问题；构建时会把它打印出来。

**包不能用 `latest`。** 清单里每个包的 `url` 钉在具体 tag 上：

```
https://github.com/<owner>/<repo>/releases/download/v1.2.3/youralias-hello-1.2.3.zip
```

因为版本不可变：同一 `(id, version)` 的内容必须永远一样。包也走 `latest` 的话，同
一个版本号在不同时间可能拉到不同字节，客户端会判定"同版本被换过"，把整个源标风险。

想冻结一个源（不再接受更新），订阅 `releases/download/<tag>/source.json` 即可。
不用 GitHub Releases 托管时，构建时给 `SOURCE_SUBSCRIBE_URL`。

---

## 目录

```
main.yaml                 源配置（手写 source: 段）
src/<插件>/index.js        插件本体（meta + run）
src/<插件>/SKILL.md        可选说明正文
scripts/build.sh           构建入口
scripts/build.mjs          真正的构建逻辑（esbuild + 清单 + 确定性 zip + 签名）
scripts/check.mjs          产物自检 + 冒烟
scripts/new-plugin.sh      生成插件骨架
.github/workflows/         CI（build）与发布（release）
docs/development-guide.md  字段、沙箱边界、常见错误
```

---

## 边界（务必知道）

插件跑在客户端的 QuickJS 里：**没有网络、没有定时器、没有 `console`、没有
`require`、没有文件系统、没有 DOM**。要设备信息之类的能力，只能通过宿主提供的
`host.call(name, argsJson)`。细节见 `docs/development-guide.md`。

可执行内容（引擎、原生工具）只能随客户端发布，源只能分发数据形态的代码——
所以这里不存在"下载运行一个二进制"的路径。
