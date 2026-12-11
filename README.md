# TcpQuality

TCP 质量检测脚本，默认检测全国三网运营商节点。

## 快速运行

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/LORdDuk/TcpQuality/main/runTcpQuality.sh)
```

探测节点与单线程测速继续使用上游配置。在线报告由本分支提交至 `tcpquality.org`。
持有报告链接的人可以查看其中的测速结果。可用 `TCPQUALITY_REPORT_API` 覆盖上传地址。

> **隐私说明**：默认开启在线报告上传，上传内容包括测试结果 CSV、HTTP 请求头中的服务器公网 IPv4/IPv6 地址，以及原始路由追踪记录（`route-traces` 压缩包）。如不希望上传，请添加 `--no-upload`（或 `--no-rank-upload`）参数，或在交互模式中选择 `n`。

## 与上游分支的差异

本仓库基于 [ibsgss/TcpQuality](https://github.com/ibsgss/TcpQuality) 与 [ningyvu/TcpQuality](https://github.com/ningyvu/TcpQuality) 维护优化，主要差异包括：

- 继承 `ningyvu/TcpQuality`：默认将在线报告上传至 `tcpquality.org`、移除推广链接，并为 `NodeQuality` / `NetQuality` 提供国内单线程测速模式（`TCPQUALITY_DOMESTIC_SPEEDTEST` / `TCPQUALITY_DOMESTIC_SPEEDTEST_CSV` / `TCPQUALITY_DOMESTIC_SPEEDTEST_PROGRESS`）。
- 额外加固与增强：修复非 root 管道启动与前台测速清理 trap、补充可选 rootfs 本地缓存（`--cache-rootfs`）、支持纯 IPv6 环境下控制面接口自适应回退、`jq` 优先解析、`tcpquality-tcpinfo.c` 并发与端口配置加固，以及离线冒烟测试与 CI Lint。

## 支持参数

- `-h`、`--help`：显示帮助信息并退出。
- `-c NUM`、`--count NUM`：设置每个节点的发包数量，范围 1-600，默认 30。
- `-s NUM`、`--size NUM`：指定 IP 包总长度，单位为 B；`0` 表示标准无负载 SYN，未指定时随机使用内置包长，过小的数值按协议最小头部发送。
- `-p NUM`、`--parallel NUM`：设置并行节点数上限，范围 1-31，默认根据可用内存自动选择；内存不足时会调低手动指定的上限。
- `-v4`、`--v4`：仅探测 IPv4。
- `-v6`、`--v6`：仅探测 IPv6。
- `--only-large`：仅探测 IPv4大包回程。
- `--cernet`：仅探测 CERNET IPv4 和 CERNET2 IPv6。
- `--all`：检测 IPv4/IPv6、CERNET/CERNET2、国际互联和单线程测速。
- `--speedtest`：完成 TCP 质量探测后，追加单线程测速。
- `--only-speedtest`：仅运行单线程测速。
- `--intl`：单独使用时仅运行国际互联；与 `-v4`、`-v6`、`--all` 等组合时追加国际互联。
- 国际互联探测包含 Telegram DC1–DC5；地址和端口从中央 `getNodes` 服务获取，中央服务每 5 分钟刷新一次，自动检测可用 IPv4/IPv6 并跳过不可用地址族。服务不可用时使用内置引导地址兜底。
- `--province CODE`：仅检测指定省份，可重复；也支持 `-bj`、`-sh`、`-gd` 等省份简写。
- `--no-upload`、`--no-rank-upload`：跳过在线报告上传与速度排名（不发送公网 IP 与路由跟踪文件）。
- `--cache-rootfs`：缓存已通过 SHA256 校验的预构建 rootfs 压缩包（也可设置 `TCPQUALITY_ROOTFS_CACHE=1`）。
- `--cache-dir DIR`：指定 rootfs 缓存目录（默认 `/var/cache/tcpquality`，对应 `TCPQUALITY_ROOTFS_CACHE_DIR`）。
- `--clean-cache`：清理本地 rootfs 缓存目录。
- `--debug`：保留临时文件并输出调试信息。

普通三网测试会使用同一批节点额外识别 UDP 回程线路，并在终端和在线报告的“UDP回程”中显示 IPv4/IPv6 线路；不探测 UDP 延迟或丢包率。UDP 线路识别会增加测试时间，中间节点不响应时线路可能显示 `Hidden`。

国际节点的每个 iPerf 测试默认最多重试 10 次，主节点和备用节点共用 45 秒尝试预算；连续 5 个端口拒绝连接或网络不可达时提前结束当前节点。可通过 `TCPQUALITY_INTERNATIONAL_IPERF_BUDGET_SECONDS` 设置 1–600 秒。DNS 解析耗时可能额外超出预算；没有 `timeout` 命令时，单次 iPerf 运行可能超过剩余预算。缩短预算可能使较慢或临时繁忙的节点显示失败。

## 许可证

本项目原创代码采用 GPL-3.0-only，详见 [LICENSE](LICENSE)。预构建 rootfs 中的 Debian 软件包、NextTrace/nexttrace-tiny 等第三方组件仍按各自许可证授权；再分发时须遵守其许可条款。

## Star History

<a href="https://www.star-history.com/?repos=ibsgss%2FTcpQuality&type=date&legend=top-left">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=ibsgss/TcpQuality&type=date&theme=dark&legend=top-left&sealed_token=Zs4QOC765auILr4Kt8LKyJ9F2B6_v7FVhAE93bGIGF_kDRms7WxmWT4bZxnJkk-Z8hthp7lXnR-hJxW_eYmEvEgzEtm7KnnOsgkO0zjLz9YvcSlnRuOte0TPYsYgJo0Brf12TkFJ0JGH-xejWEnBE0OZmJAP529da8ou3j5ASigsZ6L6PP2ISBIDa1IV" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=ibsgss/TcpQuality&type=date&legend=top-left&sealed_token=Zs4QOC765auILr4Kt8LKyJ9F2B6_v7FVhAE93bGIGF_kDRms7WxmWT4bZxnJkk-Z8hthp7lXnR-hJxW_eYmEvEgzEtm7KnnOsgkO0zjLz9YvcSlnRuOte0TPYsYgJo0Brf12TkFJ0JGH-xejWEnBE0OZmJAP529da8ou3j5ASigsZ6L6PP2ISBIDa1IV" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=ibsgss/TcpQuality&type=date&legend=top-left&sealed_token=Zs4QOC765auILr4Kt8LKyJ9F2B6_v7FVhAE93bGIGF_kDRms7WxmWT4bZxnJkk-Z8hthp7lXnR-hJxW_eYmEvEgzEtm7KnnOsgkO0zjLz9YvcSlnRuOte0TPYsYgJo0Brf12TkFJ0JGH-xejWEnBE0OZmJAP529da8ou3j5ASigsZ6L6PP2ISBIDa1IV" />
 </picture>
</a>
