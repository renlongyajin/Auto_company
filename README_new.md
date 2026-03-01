# Auto Company 并行规划开关说明

本文档说明如何在 Windows + WSL 环境下，开启/关闭 `auto-loop.sh` 的并行规划模式（方案 1：单循环 + 并行只读子任务 + 单点提交）。

## 背景

当前项目的主循环仍是单实例写入（`memories/consensus.md`、`logs/`、`.auto-loop-state`）。
为避免并发写冲突，新增的是“并行规划子任务”，而不是并行跑两个主循环实例。

## 新增脚本

- `scripts/windows/enable-parallel-planning-win.ps1`
- `scripts/windows/disable-parallel-planning-win.ps1`

## 快速使用

### 1) 开启并行规划（默认重启服务并立即生效）

```powershell
.\scripts\windows\enable-parallel-planning-win.ps1
```

### 2) 开启并指定并行规划超时（秒）

```powershell
.\scripts\windows\enable-parallel-planning-win.ps1 -PlanTimeoutSeconds 180
```

### 3) 关闭并行规划（默认重启服务并立即生效）

```powershell
.\scripts\windows\disable-parallel-planning-win.ps1
```

## 可选参数

两个脚本都支持：

- `-Distro Ubuntu`：指定 WSL 发行版（默认 `Ubuntu`）
- `-NoRestart`：只修改 `.auto-loop.env`，不自动重启 `auto-company.service`

示例：

```powershell
.\scripts\windows\enable-parallel-planning-win.ps1 -NoRestart
.\scripts\windows\disable-parallel-planning-win.ps1 -NoRestart
```

如果使用了 `-NoRestart`，请手动重启服务：

```powershell
wsl -d Ubuntu --cd /mnt/e/code/project/python/Auto-Company bash -lc "systemctl --user restart auto-company.service"
```

## 生效原理

脚本会更新仓库根目录 `.auto-loop.env` 中的参数：

- `PARALLEL_PLANNING=1|0`
- `PLAN_TIMEOUT_SECONDS=<seconds>`（仅开启脚本设置）

`auto-loop.sh` 在每轮中：

1. 先并行跑两个只读规划 worker（市场/技术）
2. 再把规划结果注入主执行 prompt
3. 由主执行流程单点写文件（避免并发写冲突）

## 如何验证已生效

### 1) 查看状态

```powershell
.\scripts\windows\status-win.ps1
```

### 2) 查看日志中是否出现并行规划标记

```powershell
.\scripts\windows\monitor-win.ps1
```

预期日志会出现类似：

- `Cycle #[n] [PLAN] Starting parallel planning workers...`
- `Cycle #[n] [PLAN] Parallel planning workers completed.`

## 常见问题

### Q1: 为什么不直接开两个主循环进程？

A: 两个主循环会同时写同一份 `consensus/log/state`，容易冲突、回滚错乱。当前方案保留单写者，安全性更高。

### Q2: 开启并行后为什么仍可能超时？

A: 并行只优化“计划阶段”，如果上游模型限流（429）或网络抖动，仍可能超时。可适当调整：

- `-PlanTimeoutSeconds`
- 启动参数 `-CycleTimeoutSeconds`

