#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo '=== 1/4 提交代码修复 ==='
git add InputGuard/ InputGuardTests/ .gitignore
git commit -m "fix: 全量修复守护逻辑、规则编辑、更新安全与交互体验

- 守护引擎：持久化锁定状态、用户活动时间窗区分主动切换、DispatchWorkItem 防抖
- 快捷键：Carbon RegisterEventHotKey 修复 Caps Lock 下 ⌘⌥P 失效
- 规则引擎：损坏数据备份回退、导入校验去重、编辑更新生效、默认规则跟随当前输入法
- 输入源管理：缓存 TIS 列表并修复通知观察者释放
- UI/UX：菜单栏图标即时刷新与缓存、指示器复用视图、多屏定位修正、权限状态刷新、本地化补全
- 安全：Sparkle EdDSA 公钥配置、日志隐私级别提升
- 新增 9 个单元测试覆盖核心逻辑"

echo '=== 2/4 提交发布配置 ==='
git add project.yml InputGuard.xcodeproj/ appcast.xml scripts/release.sh
git commit -m "chore: 发布 1.0.10 (13) 并生成签名更新源

- 版本号递增至 1.0.10 (13)
- 添加测试 target 与共享 scheme
- appcast 更新至 1.0.10（EdDSA 签名验证通过）"

echo '=== 3/4 推送到 main ==='
git push origin main

echo '=== 4/4 创建 Release 并上传 zip ==='
gh release create v1.0.10 build/InputGuard-1.0.10-13.zip \
  --title 'InputGuard 1.0.10' \
  --notes '修复规则编辑保存无效、默认规则跟随当前输入法（微信输入法）；全量修复守护逻辑、更新安全与交互体验。'

echo '=== 完成 ==='
gh release view v1.0.10 --json tagName,assets,url