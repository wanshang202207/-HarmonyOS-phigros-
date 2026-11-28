# 相对上游的改动清单

本仓库是 [sxyzc233/Phigros_HarmonyOS_adapter](https://github.com/sxyzc233/Phigros_HarmonyOS_adapter) 的 fork。
**上游代码保持原样**，本仓库只在必要处做了最小改动；下面把「上游的」和「本仓库的」划清楚。

## 参照点

| 参照 | 含义 |
| --- | --- |
| `upstream` remote | 上游仓库，可随时 `git fetch upstream` |
| tag `upstream-4.1.0.1` | 本次合并时上游的最新状态（提交 `3d844de`） |
| `main` | 上游 + 本仓库的全部改动 |
| `patches/0001-fork-delta.patch` | 把本仓库改动**原样打到当前上游**上的补丁 |

想看「我的程序到底改了什么」，一条命令：

```bash
git diff upstream/main..main -- . ':(exclude)patches' ':(exclude)docs'
```

## 新增文件（本仓库自己的代码）

| 文件 | 作用 |
| --- | --- |
| `entry/src/main/ets/pages/GameAssistant.ets` | 游戏内助手面板：仿系统宫格的工具层，含帧率请求、截屏、亮度、重新应用沉浸式、退出确认。**只从上右角把手呼出**，不使用任何手势 |

## 修改的上游文件（都是最小改动）

| 文件 | 改动 | 为什么 |
| --- | --- | --- |
| `entry/src/main/module.json5` | 删掉 `ohos.permission.INTERCEPT_INPUT_EVENT`；`orientation` 改为 `landscape` | 该权限受 ACL 保护，用普通 DevEco 调试证书签的包**根本无法安装**（`9568289 install failed due to grant request permissions failed`）；横屏锁定则是为了让 surface 不因旋转重排 |
| `AppScope/app.json5` | `bundleName` 保持 `com.rea.message.demo`；`versionCode` 提升到 `10000162` | 现有 AGC 调试证书/profile 是按老包名签发的，改名会导致装不上；versionCode 低于已装版本会被判为降级（`9568263`） |
| `entry/src/main/ets/probe/ProbeAbility.ets` | 保存窗口引用；新增 `setPreferredOrientation(LANDSCAPE)` 与 `setImmersiveModeEnabledState(true)`；`onForeground()` 每次回前台重新应用沉浸式/横屏/常亮 | 上游只在 `onWindowStageCreate` 应用一次，从后台回来系统栏会重新出现；沉浸模式还能压住顶边下滑拉出控制中心（里面有截屏/录屏按钮，会在打歌时误触并让游戏失焦暂停） |
| `entry/src/main/ets/pages/ProbePage.ets` | 助手的状态与动作、右上角把手与面板、`started` 改为 `@State`、`onBackPress` 先关面板 | 助手功能本身；`@State` 是让把手在引擎启动后能真正出现 |
| `entry/src/main/cpp/jni_emu.cpp` | 把"快照里连续 2 帧看不到某根手指就注入 UP"改成**按时间容差 80ms**，并加 `TOUCH_TIMEOUT_LIFT` 日志 | 120Hz 下 2 帧只有 16.7ms，一次掉帧就能让长条上的手指被判定抬起、长条直接断；改成按时间判定后，平台偶尔漏一帧不会再中断手势（实测一局 0 次误抬） |
| `.gitignore` | 忽略 `.sign/`、`.clangd`、`.clang-tidy` | `.sign/` 是 DevEco 26 的签名材料（含证书路径与加密密码），绝不能进仓库 |
| `LICENSE` | 保留上游版权行，追加本仓库署名 | MIT 要求保留原声明 |
| `README.md` | 增加「本仓库的附加内容」与「不提供预编译包」两节 | 说明范围，并解释为什么仓库不发布 HAP |

**刻意没动的部分**：`entry/src/main/cpp/` 里除 `jni_emu.cpp` 触摸容差那几行之外的原生代码、`tools/`、`hvigor/`、`build.ps1`、`AppScope` 的图标资源 —— 这些是上游的工作。

## 一个已知的能力缺口

`ohos.permission.INTERCEPT_INPUT_EVENT` 被移除后，上游的「独占触摸 / 输入拦截」选项在本仓库的构建里不会生效（运行时申请会返回拒绝）。除此之外的功能不受影响，游戏本体可以正常运行。

## 把本仓库的改动应用到干净的上游

```bash
git clone https://github.com/sxyzc233/Phigros_HarmonyOS_adapter.git clean
cd clean
git apply /path/to/patches/0001-fork-delta.patch
git add -A && git commit -m "apply fork changes"
```

补丁是 `git diff` 格式（不是 mailbox 格式），所以用 `git apply`；它已排除 `patches/` 与 `docs/` 自身，不含递归引用。

## 同步上游后续更新

```bash
git fetch upstream
git merge upstream/main     # 冲突通常只在 ProbePage / ProbeAbility / module.json5
```

## 重新生成补丁

```bash
git diff upstream/main..main -- . ':(exclude)patches' ':(exclude)docs' > patches/0001-fork-delta.patch
```

---

## English summary

This repository is a fork of the upstream HarmonyOS adapter. **Upstream files are kept as they are**; the fork adds one
new file (`GameAssistant.ets`, an in-game assistant panel opened from a top-right handle) plus minimal edits: an
orientation lock and a re-apply-on-resume window policy, the assistant wiring, a removed ACL-only permission (which
otherwise makes a debug-signed HAP impossible to install), and a pinned bundle name / bumped versionCode so the existing
development signature keeps working. Native code under `entry/src/main/cpp/`, `tools/` and `hvigor/` are untouched.
