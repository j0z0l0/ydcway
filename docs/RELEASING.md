# 发版手册

面向维护者。普通用户只需要在 [Releases](https://github.com/j0z0l0/ydcway/releases) 下载，不需要看这份文档。

## 一次发版要产出什么

三样，缺一样都不算发完：

| 产物 | 说明 |
|---|---|
| `ydcway-<版本>.apk` | Android 安装包，arm64，用发布证书签名 |
| `ydcway-<版本>-windows.zip` | Windows 免安装包，解压即用，内含内核与全部许可证文件 |
| `ydcway-source-<版本>.zip` | 对应源码包，含 mihomo 完整源码与构建说明，GPLv3 要求 |

三个包一起上传到同一个 GitHub Release。

## 本机发版（官方包走这条路）

```bash
# 0. 确认干净
git status --short          # 必须为空
git pull

# 1. 版本号：改 apps/client/pubspec.yaml 的 version，同时补 CHANGELOG.md
#    1.0.0+1 → 1.0.1+2（版本号+构建号，构建号每次递增）

# 2. Android
bash scripts/build_android_core.sh            # 引擎 AAR，约 5 分钟，产物不入库
bash scripts/build_android_apk.sh --release   # 需要 android/key.properties

# 3. Windows
bash scripts/package_desktop.sh               # 内含 flutter build windows 与内核组装

# 4. 源码包
bash scripts/make_source_bundle.sh

# 5. 记 SHA256，写进 Release 说明
cd dist && sha256sum desktop/ydcway-*.zip source/ydcway-source-*.zip
sha256sum ../apps/client/build/app/outputs/flutter-apk/app-release.apk
```

打完之后人工过一遍：

- [ ] `aapt2 dump badging app-release.apk` 读出包名 `com.aiydc.ydcway` 与本次版本号
- [ ] `apksigner verify --print-certs` 指纹与发布证书一致
- [ ] Windows zip 内有 `LICENSE-GPL-3.0.txt`、`THIRD_PARTY_NOTICES.md`、`wintun-LICENCE.txt`、`SOURCE_OFFER.txt`
- [ ] 源码包解开有 `ydcway/`、`mihomo/`、`BUILD-NOTES.md`
- [ ] 手机上装一遍，能连、能断、能切换节点
- [ ] Windows 解压即用，能连、断开后系统网络恢复原状

## 上传 Release

1. GitHub → Releases → Draft a new release
2. Tag 用 `v<版本>`，例如 `v1.0.0`，target 选 main
3. 标题写版本号，正文按下面模板写
4. 附上三个包
5. **先存草稿，自己下一个装上验一遍，再点发布**

### 正文模板

```markdown
## 这次改了什么

- （逐条写用户能感知的变化，不要写内部实现）

## 下载

| 平台 | 文件 | 大小 |
|---|---|---|
| Android 7.0+ / arm64 | `ydcway-x.y.z.apk` | xx MB |
| Windows 10 64 位 | `ydcway-x.y.z-windows.zip` | xx MB |
| 对应源码 | `ydcway-source-x.y.z.zip` | xx MB |

Windows 解压后双击 `启动ydcway.bat`，`ydcway_runtime` 目录不要单独挪走。
Android 直接安装；如果装过更早的版本，先卸载——包名在 1.0.0 之前叫 `com.nodeway`，两者不互通。

## 校验

```
<sha256>  ydcway-x.y.z.apk
<sha256>  ydcway-x.y.z-windows.zip
<sha256>  ydcway-source-x.y.z.zip
```

## 说明

免费节点来自互联网公开列表，未经审核、随时失效。这是应急用的临时工具，不适合当日常固定方案。
许可证为 GPL-3.0，源码在同页源码包与本仓库。
```

## 签名证书

- 证书文件与口令离线保管，**不入库、不进 CI 明文、不写进任何文档**。
- 本机发版靠 `apps/client/android/key.properties`（已 gitignore）。
- 换证书等于换身份：老用户必须卸载重装。非必要不换。
- 万一丢了证书：不能再用同名包更新，只能改包名重新发，并写进 Release 说明。

## 预发布（可选）

想先给几个人试用，用 GitHub 的 Pre-release 标记，不要发到别处。预发布包同样要签名、同样要附源码包。

## 回滚

发出去的包收不回，只能发新版本。若某版本有严重问题：

1. 立刻把该 Release 标记为 Pre-release 并在正文顶部加醒目提示，或直接删除附件。
2. 用上一版源码重新出包，版本号递增，说明里写清「替代 x.y.z」。
3. 若涉及数据格式变更，先在 issue 里说明影响与降级方法。
