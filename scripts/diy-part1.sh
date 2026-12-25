#!/bin/bash
# diy-part1: 在 feeds update 之前执行, 主要加第三方源
# 工作流调用位置: openwrt/ 目录下
set -e

# honk = dae 的 Rust 重写版 (eBPF 内核态分流), 核心自带 doona Web 面板。
# 来源: kenzok8/small —— kenzok8 的官方汇总源, 内含 honk(预编译 aarch64 核心)
#       + luci-app-honk(面板, zh-cn 翻译已随包内置)。
# 只把这两个目录拷进 package/, 不整仓做 src-git feed: small 有 60+ 个代理包
# (dae/daed/mihomo/passwall/openclash/sing-box...), 整仓引入会拖慢 feeds install,
# 还可能带来同名冲突或坏 Makefile (此前 kzsmall 源就因坏 Makefile 让 feeds install
# 直接报 "please fix .../Makefile" 失败)。
# 注意: kenzok8/openwrt-honk 源与 small 提供同名 honk/luci-app-honk 包, 二者只能取其一,
# 这里统一改用 small (honk 核心仍从 openwrt-honk 的 release 资产下载, 是同一份二进制)。
if [ ! -d package/honk ] || [ ! -d package/luci-app-honk ]; then
  rm -rf /tmp/small-src
  if git clone --depth 1 https://github.com/kenzok8/small.git /tmp/small-src; then
    cp -r /tmp/small-src/honk /tmp/small-src/luci-app-honk package/
    rm -rf /tmp/small-src
  else
    echo "WARN: 拉取 kenzok8/small (honk) 失败 (网络?), 会在 diy-part2 检查时报错"
  fi
fi

# luci-app-unishare: kenzok8/openwrt-packages、small、litte、coolsnowwolf、immortalwrt 里都没有。
# 真正来源是 xcz-ns/OpenWrt-Packages (jjm2473 的 iStoreOS 系), 取 24.10 分支的 3 个目录
# 直接放进 package/ (不整仓做 feed, 避免引入无关包与同名冲突):
#   luci-app-unishare (LuCI 页, Lua) + unishare (核心) + webdav2 (Go, unishare 依赖)
if [ ! -d package/luci-app-unishare ]; then
  rm -rf /tmp/unishare-src
  if git clone --depth 1 -b 24.10 https://github.com/xcz-ns/OpenWrt-Packages.git /tmp/unishare-src; then
    cp -r /tmp/unishare-src/luci-app-unishare /tmp/unishare-src/unishare /tmp/unishare-src/webdav2 package/
    rm -rf /tmp/unishare-src
  else
    echo "WARN: 拉取 luci-app-unishare 失败 (网络?), 会在 diy-part2 检查时报错"
  fi
fi

cat feeds.conf.default
