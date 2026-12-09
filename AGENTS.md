# flutter_v2ex

## V2EX 页面解析

- 站点 HTML 没有稳定契约，`lib/http/*.dart` 里的选择器会随改版失效。典型症状是 `Null check operator used on a null value`：详情页只显示「正文尚未缓存或更新失败」，而真正原因在 `TopicWebApi.getTopicDetail` 的 DOM 解析。
- 改解析逻辑时，把真实页面的关键结构裁剪成最小 HTML fixture，用 `test/topic_detail_parse_test.dart` 的方式跑真实的 `TopicWebApi`，不要只依赖手写示例或既有测试。
- 同一字段按「新结构优先、旧结构兜底」处理：站点会按语言和登录状态返回不同文案（如 `178 replies` / `178 条回复`），旧页面结构也可能仍然存在。
- 登录态与匿名页面的回复结构相同，额外的状态标记：收藏链接 `/favorite/topic/<id>` 或 `/unfavorite/topic/<id>`，收藏数在 `div.inner` 的 `span` 里；主题已感谢是 `#topic_thank` 内的 `span.topic_thanked`，回复已感谢是 `#thank_area_<id>` 容器加上 `thanked` 类。
- 回复总数只走 `TopicWebApi.parseReplyCount`：它扫 `#Replies` 的标题文本（跳过 `div.cell[id^=r_]` 里的回复正文），正则同时匹配 `条回复` 与 `replies`/`reply`。别再从第一个 `div.cell > span` 里取数，那里可能只有页码。

## 上游与 PR

- 仓库是 `guozhigq/flutter_v2ex` 的 fork，配置了 `upstream` remote。合并上游后冲突集中在 `lib/http/topic.dart`，按「新结构优先、旧结构兜底」取舍，别整段丢弃自己一方的语言适配或选择器兜底。
- 在这个 fork 里 `gh pr create` 默认指向 upstream 父仓库，会报 `No commits between main and ...`。必须写 `gh pr create --repo argsno/flutter_v2ex --base main --head argsno:<branch>`。

## 本地跑 App 验证登录态

- 用 Flutter 3.32.0（`fvm install 3.32.0`）。3.47/3.50 下 `extended_text_field 16.0.2`、`flutter_html 3.0.0` 编译不过；且 `flutter_html 3.0.0` 需要 `html 0.15.6`，当前 `pubspec.lock` 之上 `pub get` 会解析到 0.15.7，本地验证时用 `pubspec_overrides.yaml` 临时 pin（不要提交）。
- Xcode 27 只接受 macOS deployment target ≥ 12.0，插件 podspec 还写着 10.x；`pod install` 后把 `macos/Pods/Pods.xcodeproj` 里所有 `MACOSX_DEPLOYMENT_TARGET` 改成 12.0（`macos/Pods` 已被 gitignore）。
- 登录后的 cookie 在 `~/Library/Containers/com.guozhigq.vvex/Data/Library/Application Support/com.guozhigq.vvex/.vvexCookie/<hash>/`：`.domains` 里是 `A2`/`A2O`，`www.v2ex.com` 里是 `PB3_SESSION`/`V2EX_LANG`。用 curl 复用时 cookie 值必须原样带双引号（`A2="2|1:..."`），去掉引号就不是登录态。

## 构建 Android 正式包

- 用 `scripts/build-android.sh`：默认 arm64 + debug 签名，`--abi armv7|x64|all` 换 ABI，`--sign release` 走正式签名。
- 工具链：Flutter 3.32.0 + Java 17（脚本自动找 `~/.sdkman/candidates/java/17*`）。系统默认的 Java 11 在 Gradle 8.11.1 / AGP 8.7 下会失败。
- 脚本把 `PUB_HOSTED_URL` 固定为 `https://pub.flutter-io.cn`：`pubspec.lock` 记录的是该镜像地址，用 pub.dev 会让 pub 整体重解析，`dynamic_color` 升到 1.9.0 后其 Gradle 脚本在 Kotlin 2.1.20 下编不过。
- 仓库不含 keystore。要出与 CI 同签名的包，先准备 `android/app/vvex.jks` + `android/key.properties` 再跑 `--sign release`；debug 签名的产物不能覆盖安装正式版，也不能上架。
- `dl.google.com` 的 TLS 握手本机偶发失败（`Remote host terminated the handshake`），用 `GRADLE_PROXY=127.0.0.1:7890` 重跑。
