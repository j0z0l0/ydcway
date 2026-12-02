# ydcway 客户端

Flutter 应用本体，跨 Android 与 Windows。

完整说明见仓库根目录的 [README](../../README.md)；构建步骤、目录结构、第三方组件与隐私说明都在那里。

```bash
flutter pub get
flutter analyze && flutter test
flutter build apk --debug
```

Android 构建需要先跑 `scripts/build_android_core.sh` 生成引擎 AAR，Windows 构建需要
`scripts/prepare_desktop_runtime.sh` 把内核放进运行时目录，两者都不入库。
