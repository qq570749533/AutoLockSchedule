# 定时自动锁定

定时自动锁定：按时段每天循环切换自动锁定时间，设置页可自改时间（thin arm64e / RootHide）

## 基本信息

- 包名：`com.autolockschedule`
- 当前版本：`1.0.26`
- 架构：`iphoneos-arm64e`
- 依赖：`mobilesubstrate, preferenceloader, firmware (>= 15.0)`
- 构建：GitHub Actions，Intel 免 brew（macos-15-intel）

## 功能

- 两个时段可自改开始时间与自动锁定时间，每天循环生效。
- 默认 07:00 永不锁定、23:00 起 5 分钟自动锁定。
- 设置页居中小弹窗三列滚轮（小时/分钟/自动锁定），带刻度声与震动。
