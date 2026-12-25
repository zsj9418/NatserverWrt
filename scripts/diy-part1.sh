#!/bin/bash
# diy-part1: 在 feeds update 之前执行, 主要加第三方源
# 工作流调用位置: openwrt/ 目录下
set -e

# kenzok8 的 honk 源 (2026-11 仍在日更): honk = dae 的 Rust 重写版, eBPF 内核态分流,
# 核心自带 doona Web 面板。提供: honk(预编译 aarch64 核心) + luci-app-honk(+zh-cn 翻译)
# 2026-11-17 起取代 kenzok8/openwrt-daede (dae + daed + luci-app-daede), daed 已停更
if ! grep -q "openwrt-honk" feeds.conf.default; then
  echo 'src-git honk https://github.com/kenzok8/openwrt-honk.git' >> feeds.conf.default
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
