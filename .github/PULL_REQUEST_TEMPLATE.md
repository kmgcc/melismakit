## 改动

<!-- 一句话说明这个 PR 改变了什么可观察行为。 -->

## 为什么

<!-- 问题背景、用户场景或性能数据。 -->

## 实现要点

<!-- 关键取舍、平台差异与需要 reviewer 特别注意的地方。 -->

## 验证

<!-- 实际运行的命令与结果。 -->

- [ ] macOS：`swift build --configuration debug -Xswiftc -warnings-as-errors` 与 `swift test --configuration debug`
- [ ] iOS：`xcodebuild build -scheme MelismaKit / MelismaKitSwiftUI -destination 'generic/platform=iOS'` 与模拟器测试（如涉及共享/iOS 路径）
- [ ] 视觉/动效改动附截图或录屏
- [ ] 性能改动附同环境基准前后数字
- [ ] 已同步更新相关文档与 `CHANGELOG.md`（如适用）

## 待验证的边界

<!-- 测试覆盖之外的平台、真机或宿主场景。 -->
