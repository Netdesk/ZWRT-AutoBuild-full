# ZWRT 光猫固件配置（项目已停止）

> **项目状态：已停止**。不再执行任何定时或手动编译，本仓库仅保留最后一次发布的固件产物及对应的当前配置说明，供下载与查阅。仓库已重置为单条初始提交，不含历史版本、历史说明或历史产物。

## 最后一次产物

三款机型各 1 个 Release，每个 Release 包含 full + lite 两套固件共 10 个资产：

| 机型 | SoC | Release | 插件数（full / lite） |
|---|---|---|---|
| ZTE ZXHN G7615（电信/联通） | ZX279132 | `zte_g7615-261230-1650` | 26 / 19 |
| ZTE ZXHN G7615V2（电信/联通 FTTR 主网关，电信版已实机验证） | ZX279133 | `zte_g7615v2-261230-1650` | 26 / 19 |
| ZTE ZXHN F7005TV3（电信 10G-EPON 光猫） | ZX279133 | `zte_f7005tv3-261230-1650` | 25 / 19 |

每机型的 10 个资产为：`*-squashfs-sysupgrade-full.bin`、`*-initramfs-full.itb`、`*-squashfs-sysupgrade-lite.bin`、`*-initramfs-lite.itb`、`SHA256SUMS-full.txt`、`SHA256SUMS-lite.txt`、`packages-<机型>-full.txt`、`packages-<机型>-lite.txt`、`build-info-<机型>-full.txt`、`build-info-<机型>-lite.txt`。

固件源码基准：`fxfall/ZWRT` `next` 分支 @ `780d98e20c50f27b3e0e79171797d2314e2309d0`；SQM 应用规则库 SHA256 `17acf74a571f871799a23eaef022290bc9837e4aac4304ddc21806e166b7314d`。

## 固件构成

- **双变体**：**full 全插件版**保留全部插件，含 Mesh 主控 `zmeshd` + `luci-app-zmesh`（LuCI「网络 → Mesh Network」，首次启动默认关闭保护，需时手动启用）；G7615 / G7615V2 的 full 版额外含 `luci-app-zte-fttr`（FTTR 下行与光拓扑管理）。**lite 精简版**不含 IPTV 三件套（`xupnpd` / `luci-app-xupnpd` / `luci-app-udpxy`）、`luci-app-lumen`、`luci-app-zte-fttr`、`zte-fttrd`、`zmeshd`、`luci-app-zmesh`（共 8 项）。
- **代理**：仅 OpenClash（LuCI「服务 → OpenClash」），内置 Mihomo(Meta) arm64 预编译内核 `/etc/openclash/core/clash_meta`，刷机后离线可直接启动。
- **主题**：Lusion 玻璃拟态主题为默认主题，保留系统默认 bootstrap 兜底。
- **SQM 应用识别**：`/etc/sqm-npu/oaf.db` 为 ZOAF v2 外部应用特征库（M-OS 26.12.08，887 应用 / 1466 条域名规则 / 16 分类，由上游 `compile-oaf-db.py` 编译），随固件内置，刷机即启用七层应用识别与 Q0–Q7 队列划分；可在 LuCI「网络 → ZTE SQM → 规则中心」替换或补充 `custom_oaf.cfg`。
- **去广告**：AdGuard Home（官方 v1.0.3 arm64 预编译二进制 + LuCI「服务 → AdGuard Home」界面），UCI 默认 `enabled=0`，不影响原 DNS，启用时由 AGH 接管 DNS 53 端口。
- **ZTE 功能**：`luci-app-zte-pon`、`luci-app-zte-sqm`、`luci-app-zte-oc`（NPU / CCI / NPPT 频率调节，默认 `enabled=0` 带 20 秒回滚保护）、`luci-app-zte-iptv`、`luci-app-fwupdate`；full 版 G7615 / G7615V2 另含 `luci-app-zte-fttr`。
- **本地补丁**：`zte_g7615v2` 电信版 DTS 灯位修正（上游 issue #414）：电源 `gpio1.6`、无线 `gpio1.13`、WPS `gpio0.6`。

## 内置插件清单（full）

以下为 full 全插件版清单；精确包列表以各 Release 的 `packages-<机型>-full.txt` / `packages-<机型>-lite.txt` 为准。所有 `luci-app-*` 均带 LuCI 管理界面。

| 类别 | 插件 / 包 | 说明 |
|---|---|---|
| 基础 | `luci`、`luci-i18n-base-zh-cn`、`luci-i18n-firewall-zh-cn` | LuCI 管理界面与中文语言 |
| 工具 | `luci-app-ttyd`、`curl`、`ca-bundle` | 网页终端、下载工具、CA 证书 |
| 流量监控 | `luci-app-nlbwmon` | 按 IP/端口/接口统计流量并出图（状态 → 流量监控） |
| 家庭网络 | `luci-app-arpbind` | IP/MAC 绑定防蹭网（网络 → IP/MAC 绑定） |
| 系统运维 | `luci-app-autoreboot`、`luci-app-filemanager` | 定时重启；网页上传/下载文件 |
| 代理 | `luci-app-openclash`、`/etc/openclash/core/clash_meta` | OpenClash 代理与内置 Mihomo(Meta) 内核 |
| IPTV/媒体 | `xupnpd`、`luci-app-xupnpd`、`luci-app-udpxy`、`luci-app-zte-iptv` | DLNA/UPnP 媒体服务、组播转单播与 IPTV 管理 |
| ZTE 功能 | `luci-app-zte-pon`、`luci-app-zte-sqm`、`luci-app-zte-oc`、`luci-app-fwupdate` | PON 光链路、NPU 硬件 SQM、频率调节、在线升级 |
| ZTE 功能（G7615 / G7615V2 full 专属） | `luci-app-zte-fttr`（依赖 `zte-fttrd`） | FTTR 下行与光拓扑管理 |
| 应用识别 | `/etc/sqm-npu/oaf.db` | ZOAF v2 外部应用特征库，887 应用 |
| Mesh 主控（仅 full） | `zmeshd`、`luci-app-zmesh` | Wi-Fi Mesh 主控，LuCI「网络 → Mesh Network」，首次启动默认关闭 |
| 运维 | `luci-app-lumen` | DDNS / 证书 / 反代 / 端口转发 / 备份一体面板 |
| 去广告 | `adguardhome`、`luci-app-adguardhome` | DNS 级广告/追踪拦截，LuCI「服务 → AdGuard Home」，默认 `enabled=0` |

当前配置显式关闭 `-prplmesh`、`-prplmesh-helper`（不编入上游板级默认 prplMesh），Mesh 主控为 `zmeshd`。

## 仓库结构

```
ZWRT-AutoBuild/
├── targets.conf                           # 机型矩阵
├── plugins.conf                           # full 通用插件清单
├── plugins-lite.exclude.conf              # lite 剔除清单
├── plugins-<机型>.conf                    # 机型专属插件
├── packages.extra.conf                    # 外部包源与 ref
├── packages/adguardhome/                  # AdGuardHome arm64 预编译本地包
├── files/etc/sqm-npu/oaf.db               # SQM ZOAF v2 应用特征库
├── CHANGELOG.md                           # 当前固件配置基准（不含历史变更）
└── README.md
```

## 刷机要点

1. 核对文件名里的机型与你的设备一致
2. 备份原厂固件与当前配置（`sysupgrade -b`）
3. `*-squashfs-sysupgrade.bin` → 系统内升级（LuCI 或 `sysupgrade`）
4. `*-initramfs.itb` → U-Boot 首次刷入 / 救砖（内存引导，不写闪存）
5. 刷后首次登录**立即修改密码**（默认 `192.168.1.1`，root，空密码）

> **G7615V2 电信版与联通版通用**：同一 `zte_g7615v2` 固件 profile，上游刷机文档记载中国电信版（原厂 `V3.0.0P1N7`）已实机完整五步刷机验证通过，中国联通版（`V3.0.5P1N25`）分区与引导结构一致。两版仅原厂 `mtdparts` 中 `0x01100000` 处分区命名（`dbus` / `preplugin`）及 U-Boot 版本不同，前 23 MiB 与尾部 1 MiB BBT 只读保护红线、ZWRT 重划的 `kernel 16 MiB + ubi 216 MiB` 完全一致。刷机前务必以本机 `printenv` 与 `mtd list` 实测为准，**严禁刷写 `mtd0`（u-boot）**，建议先用 `initramfs.itb` 内存启动验证。

> 刷机有风险。F7005TV3 为无 Wi-Fi 光猫；G7615 上游标注"测试中"，请确认能自行救砖再刷。

固件按"原样"提供，不对设备损坏或数据丢失负责。
