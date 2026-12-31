#!/usr/bin/env bash
# MelismaKit 本地与 CI 共用的验证入口。
# 用法: script/verify.sh <macos|ios|release|all> [--report PATH]

set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
  cat <<'EOF'
用法: script/verify.sh <macos|ios|release|all> [--report PATH]

  macos    Xcode 整包构建、SwiftPM Debug 严格构建与测试、语料、架构、文档链接、公共 API 兼容性和 macOS 独立消费者构建与测试
  ios      Xcode 整包及六个公开产物的 iOS 构建、iOS 模拟器测试、iOS 独立消费者构建与测试
  release  Release 严格构建、性能门禁和确定性渲染探针（需要 Metal）
  all      依次执行 macos、ios、release

环境变量:
  VERIFY_LOG_DIR     日志、产物与默认报告目录（默认 .local/verify）
  API_BASELINE_REF   传给 check_api_compatibility.sh 的基线标签
EOF
}

if (($# == 0)); then
  usage >&2
  exit 2
fi
case "$1" in
  -h | --help)
    usage
    exit 0
    ;;
esac

mode="$1"
shift
report=""
while (($# > 0)); do
  case "$1" in
    --report)
      if (($# < 2)); then
        usage >&2
        exit 2
      fi
      report="$2"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "未知参数: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$mode" in
  macos | ios | release | all) ;;
  *)
    echo "未知模式: $mode" >&2
    usage >&2
    exit 2
    ;;
esac

log_root="${VERIFY_LOG_DIR:-.local/verify}"
commit="$(git rev-parse HEAD)"
short_sha="$(git rev-parse --short=12 "$commit")"
stamp="$(date '+%Y%m%d-%H%M%S')"
event_head="${VERIFY_HEAD_SHA:-$commit}"

branch="$(git rev-parse --abbrev-ref HEAD)"
if [[ -n "${GITHUB_REF:-}" ]]; then
  branch="$branch ($GITHUB_REF)"
fi
dirty_status="$(git status --porcelain)"
if [[ -z "$dirty_status" ]]; then
  tree_state="clean"
else
  tree_state="dirty"
fi
macos_info="$(sw_vers -productVersion) ($(sw_vers -buildVersion))"
xcode_info="$(xcodebuild -version | paste -sd ' ' -)"
swift_info="$(swift --version 2>&1 | paste -sd ' ' -)"
arch="$(uname -m)"
started="$(date '+%Y-%m-%d %H:%M:%S %Z')"
targets=()

run_dir="$log_root/${mode}-${short_sha}-${stamp}"
mkdir -p "$run_dir"
report="${report:-$run_dir/report.md}"
mkdir -p "$(dirname "$report")"
steps_md="$run_dir/steps.md"
: >"$steps_md"

run_step() {
  local name="$1"
  shift
  local log="$run_dir/$name.log"
  echo "▶ $name"
  {
    echo "### $name"
    echo '```sh'
    printf '%q ' "$@"
    echo
    echo '```'
  } >>"$steps_md"
  local status
  set +e
  "$@" 2>&1 | tee "$log"
  status=${PIPESTATUS[0]}
  set -e
  if ((status == 0)); then
    echo "结果：通过（exit 0）" >>"$steps_md"
    echo >>"$steps_md"
  else
    echo "结果：失败（exit ${status}）" >>"$steps_md"
    echo >>"$steps_md"
    echo "步骤 $name 失败（exit ${status}），日志：$log" >&2
    exit "$status"
  fi
}

verify_macos() {
  targets+=("macOS ($arch)")
  run_step macos-manifest bash -c 'swift package dump-package >/dev/null'
  run_step macos-package-xcode xcodebuild build -scheme MelismaKit-Package \
    -destination "platform=macOS,arch=$arch" -quiet CODE_SIGNING_ALLOWED=NO
  run_step macos-playground xcodebuild build -project Examples/MelismaPlayground/MelismaPlayground.xcodeproj \
    -scheme MelismaPlayground -destination "platform=macOS,arch=$arch" -quiet CODE_SIGNING_ALLOWED=NO
  run_step macos-build swift build --configuration debug --build-tests -Xswiftc -warnings-as-errors
  run_step macos-tests swift test --configuration debug --skip-build
  run_step macos-fixtures swift run --quiet MelismaKitBench --verify-fixtures
  run_step macos-architecture bash script/check-architecture.sh --strict
  run_step macos-docs python3 script/check_docs.py
  run_step macos-api bash script/check_api_compatibility.sh
  run_step macos-consumer-smoke swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
  run_step macos-consumer-tests swift test --package-path Examples/ConsumerSmoke --configuration debug -Xswiftc -warnings-as-errors
}

verify_ios() {
  run_step ios-manifest bash -c 'swift package dump-package >/dev/null'
  run_step ios-package-xcode xcodebuild build -scheme MelismaKit-Package \
    -destination 'generic/platform=iOS' -quiet CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
  run_step ios-playground xcodebuild build -project Examples/MelismaPlayground/MelismaPlayground.xcodeproj \
    -scheme MelismaPlayground -destination 'generic/platform=iOS' -quiet CODE_SIGNING_ALLOWED=NO
  local product
  for product in MelismaModel MelismaKit MelismaFormats MelismaBackground MelismaControls MelismaStage; do
    run_step "ios-build-$product" xcodebuild build -scheme "$product" -destination 'generic/platform=iOS' \
      -quiet CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
  done

  local selection udid device_name runtime_name
  selection="$(python3 - <<'PY'
import json, re, subprocess

data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
candidates = []
for runtime, devices in data.get("devices", {}).items():
    match = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = (int(match.group(1)), int(match.group(2)))
    if version < (18, 0):
        continue
    for device in devices:
        if device.get("isAvailable") and "iPhone" in device.get("name", ""):
            candidates.append((version, device["name"], device["udid"]))
if not candidates:
    raise SystemExit("No iOS 18+ iPhone simulator available")
version, name, udid = max(candidates, key=lambda item: (item[0], item[1]))
print(f"{udid}|{name}|iOS {version[0]}.{version[1]}")
PY
)"
  IFS='|' read -r udid device_name runtime_name <<<"$selection"
  targets+=("iOS Simulator: $device_name ($runtime_name, $udid)")

  run_step ios-sim-boot xcrun simctl bootstatus "$udid" -b
  run_step ios-tests xcodebuild test -scheme MelismaKitTests \
    -destination "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO \
    -resultBundlePath "$run_dir/MelismaKit.xcresult"
  run_step ios-consumer-smoke bash -c \
    'cd Examples/ConsumerSmoke && xcodebuild build -scheme ConsumerSmoke -configuration Release -destination "generic/platform=iOS" -quiet CODE_SIGNING_ALLOWED=NO'
  run_step ios-consumer-tests bash -c \
    'cd Examples/ConsumerSmoke && xcodebuild test -scheme ConsumerSmoke -destination "platform=iOS Simulator,id=$1" -parallel-testing-enabled NO -quiet CODE_SIGNING_ALLOWED=NO' _ "$udid"
}

verify_release() {
  targets+=("macOS Release ($arch)")
  run_step release-metal xcrun swift -e \
    'import Metal; import Foundation; guard let device = MTLCreateSystemDefaultDevice() else { FileHandle.standardError.write(Data("Metal device unavailable\n".utf8)); exit(1) }; print(device.name)'
  run_step release-build swift build --configuration release -Xswiftc -warnings-as-errors
  run_step release-bench bash -c \
    'swift run -c release --quiet MelismaKitBench --scale 120 --json > "$1/bench.json"' _ "$run_dir"
  run_step release-bench-gate python3 script/bench_gate.py "$run_dir/bench.json"
  run_step release-probe bash -c \
    'swift run -c release --quiet MelismaKitProbe Sources/MelismaKitDemo/Resources/complex.ttml "$1/probe" 2 760 720 --paused > "$1/probe.json"' _ "$run_dir"
  run_step release-probe-artifacts bash -c \
    'test -s "$1/probe/frame.png" && test -s "$1/probe/trace.json" && test -s "$1/probe/timing.json"' _ "$run_dir"
}

finish_report() {
  local rc="$1"
  set +e
  local finished result_line uncovered
  finished="$(date '+%Y-%m-%d %H:%M:%S %Z')"
  if ((rc == 0)); then
    result_line="通过"
  else
    result_line="失败（exit ${rc}）"
  fi
  case "$mode" in
    macos)
      uncovered="iOS 构建、模拟器测试与 iOS 消费者构建/测试（使用 ios 模式）；真机、物理 120 Hz 与人工视觉/交互验收；Release 性能门禁与渲染探针（使用 release 模式）。"
      ;;
    ios)
      uncovered="macOS 构建、测试、架构、文档链接与公共 API 兼容性检查（使用 macos 模式）；真机、物理 120 Hz 与人工视觉/交互验收。"
      ;;
    release)
      uncovered="真机、物理 120 Hz 与人工视觉/交互验收；iOS 构建与模拟器测试（使用 ios 模式）；架构、文档链接与公共 API 兼容性检查（使用 macos 模式）；CHANGELOG/标签元数据检查（由 Release candidate 工作流在调用本模式前运行 script/check_release.py，本地需单独运行）。"
      ;;
    all)
      uncovered="真机、物理 120 Hz 与人工视觉/交互验收；GitHub Actions 远程运行结果（如另行触发）；CHANGELOG/标签元数据检查（由 Release candidate 工作流或单独运行 script/check_release.py 完成）。"
      ;;
  esac
  if [[ -f "$run_dir/macos-api.log" ]] && grep -q 'skipping public API comparison' "$run_dir/macos-api.log"; then
    uncovered="$uncovered 公共 API 兼容性比较因缺少可用的 stable v* 基线标签而跳过。"
  fi

  {
    printf '# MelismaKit 验证报告\n\n'
    printf -- '- 结果: %s\n' "$result_line"
    printf -- '- 模式: `%s`\n' "$mode"
    printf -- '- Commit（检出 HEAD）: `%s`\n' "$commit"
    if [[ "$event_head" != "$commit" ]]; then
      printf -- '- PR/触发事件 Head Commit: `%s`\n' "$event_head"
    fi
    printf -- '- 分支: `%s`\n' "$branch"
    printf -- '- 工作树: %s\n' "$tree_state"
    if [[ "$tree_state" == "dirty" ]]; then
      printf -- '  - 有未提交修改，本报告不代表已提交 Commit 的完整验证。\n'
      printf '```text\n%s\n```\n' "$dirty_status"
    fi
    printf -- '- 目标平台: %s\n' "${targets[*]:-未记录}"
    printf -- '- macOS: %s\n' "$macos_info"
    printf -- '- Xcode: %s\n' "$xcode_info"
    printf -- '- Swift: %s\n' "$swift_info"
    printf -- '- 架构: %s\n' "$arch"
    printf -- '- 运行时间: %s ～ %s\n' "$started" "$finished"
    printf -- '- 日志与产物目录: `%s`\n' "$run_dir"
    if [[ -s "$run_dir/bench.json" ]]; then
      printf -- '- 性能数据: `%s/bench.json`\n' "$run_dir"
    fi
    if [[ -d "$run_dir/probe" ]]; then
      printf -- '- 渲染探针输出: `%s/probe`\n' "$run_dir"
    fi
    if [[ -d "$run_dir/MelismaKit.xcresult" ]]; then
      printf -- '- 测试结果包: `%s/MelismaKit.xcresult`\n' "$run_dir"
    fi
    printf '\n## 执行命令\n\n'
    cat "$steps_md"
    printf '## 测试汇总\n\n'
    python3 - "$run_dir" <<'PY'
import pathlib
import re
import sys

run_dir = pathlib.Path(sys.argv[1])
logs = sorted(run_dir.glob("*-tests.log"))
if not logs:
    print("本次模式未运行 XCTest/单元测试。")
for log in logs:
    lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
    total = skipped = failed = 0
    found = False
    for index, line in enumerate(lines):
        if re.match(r"^Test Suite 'All tests' (?:passed|failed)", line) and index + 1 < len(lines):
            match = re.search(
                r"Executed (\d+) tests, with (?:(\d+) tests? skipped and )?(\d+) failures",
                lines[index + 1],
            )
            if match:
                found = True
                total += int(match.group(1))
                skipped += int(match.group(2) or 0)
                failed += int(match.group(3))
    print(f"### {log.name}")
    if found:
        print(f"- 汇总：执行 {total} 项，失败 {failed} 项，跳过 {skipped} 项")
    else:
        print("- 未能从日志解析 XCTest 汇总，请查看日志。")
    skipped_cases = []
    failed_cases = []
    for line in lines:
        match = re.search(r"Test Case '([^']+)' skipped", line)
        if match:
            skipped_cases.append(match.group(1))
        match = re.search(r"Test Case '([^']+)' failed", line)
        if match:
            failed_cases.append(match.group(1))
    if failed_cases:
        print("- 失败项：")
        for name in sorted(set(failed_cases)):
            print(f"  - `{name}`")
    if skipped_cases:
        print("- 跳过项：")
        for name in sorted(set(skipped_cases)):
            print(f"  - `{name}`")
    st_total = st_failed_runs = 0
    st_lines = []
    for line in lines:
        if "Test run with" in line and "0 tests in 0 suites" not in line:
            st_lines.append(line.strip())
            match = re.search(r"Test run with (\d+) tests? in (\d+) suites? (passed|failed)", line)
            if match:
                st_total += int(match.group(1))
                if match.group(3) == "failed":
                    st_failed_runs += 1
    if st_lines:
        if st_total:
            print(f"- Swift Testing：执行 {st_total} 项，失败运行 {st_failed_runs} 次")
        else:
            for line in st_lines:
                print(f"- Swift Testing：{line}")
    print()
PY
    printf '## 未覆盖范围\n\n%s\n' "$uncovered"
  } >"$report"

  printf '\n===== 验证报告 =====\n'
  cat "$report"
  printf '====================\n'
}

trap 'rc=$?; finish_report "$rc"; exit "$rc"' EXIT

case "$mode" in
  macos) verify_macos ;;
  ios) verify_ios ;;
  release) verify_release ;;
  all)
    verify_macos
    verify_ios
    verify_release
    ;;
esac
