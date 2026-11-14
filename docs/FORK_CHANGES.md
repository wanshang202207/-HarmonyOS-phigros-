# 相对上游的改动清单

本仓库是 [sxyzc233/Phigros_HarmonyOS_adapter](https://github.com/sxyzc233/Phigros_HarmonyOS_adapter) 的 fork。
**上游代码保持原样**，本仓库只在必要处做了最小改动；下面把「上游的」和「本仓库的」划清楚。

## 三个参照点

| 参照 | 含义 |
| --- | --- |
| tag `upstream-1.0.6`（提交 `835e5fc`） | 上游 1.0.6 的原始状态，一行没改 |
| `main` | 上游 + 本仓库的全部改动 |
| `patches/0001-game-assistant.patch` | 把本仓库改动**原样打到干净上游**上的补丁 |

想看「我的程序到底改了什么」，一条命令：

```bash
git diff upstream-1.0.6..main
```

## 新增文件（本仓库自己的代码）

| 文件 | 作用 |
| --- | --- |
| `entry/src/main/ets/pages/GameAssistant.ets` | 游戏内助手面板：仿系统宫格的工具层，含锁刷新率、防误触、截屏、亮度、重新应用沉浸式、退出确认。只从上右角把手呼出，不使用任何手势 |

## 修改的上游文件（都是最小改动）

| 文件 | 改动 | 规模 |
| --- | --- | --- |
| `entry/src/main/module.json5` | `orientation` 由 `auto_rotation_landscape` 改为 `landscape`，锁死横屏 | 1 行 |
| `build-profile.json5` | 去掉写死的 `compileSdkVersion`（改用 IDE 内置 SDK）；product 加 `signingConfig` 引用 | 2 行 |
| `entry/src/main/ets/probe/ProbeAbility.ets` | 新增 `applyGameWindow()`（沉浸式 / 隐藏系统栏 / 常亮 / 锁横屏），`onForeground()` 里重应用；`refreshNetwork()` 支持刷新率锁定 | +43 行 |
| `entry/src/main/ets/pages/ProbePage.ets` | 助手的状态与动作、右上角把手、`onBackPress` 防误触、`expandSafeArea` | +199 行 |
| `.gitignore` | 忽略 `.sign/`（DevEco 26 的签名材料）、`.clangd`、`.clang-tidy` | +7 行 |
| `LICENSE` | 保留上游版权行，追加本仓库署名（MIT 要求保留原声明） | +1 行 |
| `README.md` | 增加「本仓库的附加内容」与「不提供预编译包」两节 | +13 行 |

**刻意没动的部分**：`tools/`（`prepare_game.py`、`bootstrap-files.json`）、`entry/src/main/cpp/` 全部原生代码、`hvigor/`、`build.ps1`、`AppScope/` —— 这些是上游的工作，本仓库一行未改。

## 把本仓库的改动应用到干净的上游

```bash
git clone https://github.com/sxyzc233/Phigros_HarmonyOS_adapter.git clean
cd clean
git apply /path/to/patches/0001-game-assistant.patch
git add -A && git commit -m "apply fork changes"
```

补丁是 `git diff` 格式（不是 mailbox 格式），所以用 `git apply` 而不是 `git am`；它已排除 `patches/` 自身，不含递归引用。

## 同步上游后续更新

```bash
git fetch upstream
git merge upstream/main     # 冲突通常只出现在 ProbePage / ProbeAbility 两处
```

## 重新生成补丁

```bash
git diff upstream-1.0.6..main -- . ':(exclude)patches' > patches/0001-game-assistant.patch
```

---

## English summary

This repository is a fork of the upstream adapter. **Upstream files are kept as they are**; the fork only adds one new file
(`GameAssistant.ets`, the in-game assistant panel) plus minimal edits to four source files, the build manifest, `.gitignore`,
`LICENSE` and `README.md`. The tag `upstream-1.0.6` marks the untouched upstream state, `git diff upstream-1.0.6..main`
is exactly "what this fork adds", and `patches/0001-game-assistant.patch` applies those changes onto a pristine upstream
checkout. Native code under `entry/src/main/cpp/`, `tools/`, `hvigor/` and `build.ps1` are untouched.
