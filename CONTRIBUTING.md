# 参与开发

谢谢你有兴趣。这个项目的目标是长期可维护，改动宁可小一点、说明清楚一点。

## 环境准备

见 [README](README.md#从源码构建)。最短路径：

```bash
bash scripts/build_android_core.sh     # 一次就够，产物 25MB
cd apps/client && flutter pub get
flutter analyze && flutter test
```

改 Android 原生层或引擎适配层时，才需要重跑 `build_android_core.sh`。

## 提交之前

四条必过，缺一条 PR 不会合：

```bash
cd apps/client && flutter analyze && flutter test
cd packages/domain && dart test
cd packages/engine_contracts && dart test
```

涉及界面改动的，顺手看一眼 `apps/client/test/goldens/` 里的四张基准图有没有过期。

## 分支与提交

- 从 `main` 切分支，命名 `feat/xxx`、`fix/xxx`、`docs/xxx`。
- 提交信息用中文或英文都行，第一行说清做了什么，正文讲为什么。一个提交做一件事。
- 不要提交 `build/`、`dist/`、`*.aar`、证书、`key.properties`、真实节点链接。`.gitignore` 已覆盖，别用 `git add -f` 绕过。

## 代码约定

- 界面文案统一简体中文，不用英文短语混排。
- 领域模型不依赖平台实现；平台差异放 `EngineAdapter` 后面。
- 不引入未经许可证审查的依赖。加依赖前先看 `licenses/THIRD_PARTY_NOTICES.md` 的记录方式，按同样格式补一条。
- 不新增遥测、统计、崩溃上报 SDK。这个项目刻意不做。
- 引擎二进制只接受官方预签名构建，按 SHA256 校验，不自己编译分发。

## PR

- 说明改了什么、为什么、怎么验证的。只写「修复了一些问题」的 PR 会退回。
- 行为有变化的，同时更新 `docs/` 里受影响的文档与 `CHANGELOG.md`。
- 安全相关改动请在 PR 里注明，评审会走更严的路径。

## 许可证

提交即表示你同意以 GPL-3.0 授权你的贡献。不要提交你无权授权他人使用的代码，包括从无许可证仓库复制的内容。