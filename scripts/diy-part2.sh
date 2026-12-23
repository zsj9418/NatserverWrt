#!/bin/bash
# diy-part2: 在 feeds install 之后、copy .config 之前执行
# 工作流调用位置: openwrt/ 目录下
# 主要做: 主机名、IP、版本标识等轻量定制, 不动内核

echo "===== 构建目标确认 ====="
echo "branch: $(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
echo "commit: $(git log -1 --format='%h %s' 2>/dev/null || echo unknown)"
echo "kernel: $(grep -E '^KERNEL_PATCHVER' target/linux/qualcommax/Makefile 2>/dev/null || echo unknown)"
# 1. 默认 LAN IP 改成 192.168.100.1
sed -i 's/192\.168\.1\.1/192.168.100.1/g' package/base-files/files/bin/config_generate
if ! grep -q '192\.168\.100\.1' package/base-files/files/bin/config_generate; then
  echo "ERROR: LAN 默认 IP 192.168.100.1 未生效" >&2; exit 1
fi
# 2. 默认主机名 -> NatserverWrt (顶栏侧边品牌等取 hostname)
sed -i "s/hostname='[^']*'/hostname='NatserverWrt'/g" package/base-files/files/bin/config_generate
if ! grep -q "hostname='NatserverWrt'" package/base-files/files/bin/config_generate; then
  echo "ERROR: hostname NatserverWrt 未生效" >&2; exit 1
fi
# 3. 固件名 -> NatserverWrt (CONFIG_VERSION_DIST 符号不存在, 改 version.mk 的兜底值;
#    影响镜像文件名前缀 + DISTRIB_ID + openwrt_release 的 %D 显示)
sed -i 's/\$(VERSION_DIST),OpenWrt)/$(VERSION_DIST),NatserverWrt)/' include/version.mk
if ! grep -q '$(VERSION_DIST),NatserverWrt)' include/version.mk; then
  echo "ERROR: VERSION_DIST NatserverWrt 未生效" >&2; exit 1
fi
# 4. 固件版本描述 (LuCI 概览/登录窗口的 Firmware Version)
if [ -f package/base-files/files/etc/openwrt_release ]; then
  echo "DISTRIB_DESCRIPTION='NatserverWrt snapshot + honk (RE-SS-01)'" >> package/base-files/files/etc/openwrt_release
fi

# 4. 确认 honk feed 已就位 (diy-part1 加的是 kenzok8/openwrt-honk)
./scripts/feeds list | grep -E "^(honk|luci-app-honk|luci-app-honk-zh-cn|v2ray-geo)" || echo "WARN: honk 相关 feed 未列出, 请检查 diy-part1 是否生效"
# 5. RE-SS-01 内核分区扩到 12M (照抄 istoreos 方案: HLOS12M GPT + U-Boot /big.html)
#    只改 Device/jdcloud_re-ss-01 块, 不动 re-cs-02/re-cs-07/nn6000 的 6144k
sed -i '/^define Device\/jdcloud_re-ss-01$/,/^endef$/s/KERNEL_SIZE := 6144k/KERNEL_SIZE := 12288k/' target/linux/qualcommax/image/ipq60xx.mk
if ! sed -n '/^define Device\/jdcloud_re-ss-01$/,/^endef$/p' target/linux/qualcommax/image/ipq60xx.mk | grep -q 'KERNEL_SIZE := 12288k'; then
  echo "ERROR: RE-SS-01 KERNEL_SIZE 12288k 补丁未生效 (上游块结构变了?)" >&2
  exit 1
fi
if [ "$(grep -c 'KERNEL_SIZE := 12288k' target/linux/qualcommax/image/ipq60xx.mk)" != "1" ]; then
  echo "ERROR: 12288k 出现次数不是 1, 可能误改了其他设备" >&2
  exit 1
fi
echo "OK: RE-SS-01 KERNEL_SIZE := 12288k"
# 6. 浏览器标签页标题 + 登录窗口大标题 (fanchmwrt 主题硬编码 FanchmWrt, 与 hostname 无关)
sed -i 's|<title>FanchmWrt</title>|<title>NatserverWrt</title>|' package/fcm/luci-theme-fanchmwrt/ucode/template/themes/fanchmwrt/header.ut
if ! grep -q '<title>NatserverWrt</title>' package/fcm/luci-theme-fanchmwrt/ucode/template/themes/fanchmwrt/header.ut; then
  echo "ERROR: 浏览器标签 <title>NatserverWrt</title> 未生效 (header.ut 结构变了?)" >&2; exit 1
fi
sed -i "s/'FanchmWrt'/'NatserverWrt'/" package/fcm/luci-theme-fanchmwrt/htdocs/luci-static/resources/view/fanchmwrt/sysauth.js
if ! grep -q "'NatserverWrt'" package/fcm/luci-theme-fanchmwrt/htdocs/luci-static/resources/view/fanchmwrt/sysauth.js; then
  echo "ERROR: 登录窗口标题 NatserverWrt 未生效 (sysauth.js 结构变了?)" >&2; exit 1
fi
if grep -q "'FanchmWrt'" package/fcm/luci-theme-fanchmwrt/htdocs/luci-static/resources/view/fanchmwrt/sysauth.js; then
  echo "ERROR: sysauth.js 仍残留 'FanchmWrt'" >&2; exit 1
fi
echo "OK: 标签页/登录窗口标题 -> NatserverWrt"
# 7. 放开 GOTOOLCHAIN (26.05 线 run 43382238766 失败的直接原因)
#    26.05 固定的 packages feed 只到 golang 1.26.3, 而 dae/daed 的 go.mod 写的是
#    `go 1.27.0`, 加上 golang-package.mk 硬编码 GOTOOLCHAIN=local, 于是直接报:
#      go: go.mod requires go >= 1.27.0 (running go 1.26.3; GOTOOLCHAIN=local)
#    26.11 的 feeds 不锁 commit, 默认 golang 已经是 1.27, 正常情况下用不到这段;
#    但 feed 会漂移, 留着这段当保险: 有 local 就改成 auto, 改成 auto 后 1.2x 会
#    按需拉新工具链, 其余 Go 包照旧。
GPM=feeds/packages/lang/golang/golang-package.mk
if [ ! -f "$GPM" ]; then
  echo "ERROR: 找不到 $GPM (feeds install 未完成?)" >&2; exit 1
fi
if grep -q 'GOTOOLCHAIN=local' "$GPM"; then
  sed -i 's/GOTOOLCHAIN=local/GOTOOLCHAIN=auto/g' "$GPM"
fi
if grep -q 'GOTOOLCHAIN=auto' "$GPM"; then
  echo "OK: GOTOOLCHAIN -> auto"
elif grep -q 'GOTOOLCHAIN' "$GPM"; then
  echo "WARN: GOTOOLCHAIN 存在但既非 local 也非 auto: $(grep -o 'GOTOOLCHAIN=[a-z]*' "$GPM" | head -1)"
else
  echo "WARN: golang-package.mk 里没有 GOTOOLCHAIN 设置 (go 默认 auto, 可接受)"
fi
echo "go 默认版本: $(grep -E '^GO_DEFAULT_VERSION' feeds/packages/lang/golang/golang-values.mk 2>/dev/null || echo unknown)"
echo "diy-part2 done"
#!/bin/bash
sed -i 's/kmod-fs-ext4/kmod-fs-ext4 kmod-fs-ntfs3 kmod-fs-vfat ntfs3-mount kmod-nls-utf8 kmod-nls-cp936 kmod-nls-iso8859-1 ntfs-3g block-mount/' feeds/base/package/base-files/files/etc/config/fstab 2>/dev/null || true
mkdir -p files/etc/hotplug.d/block
cat > files/etc/hotplug.d/block/10-mount << 'EOF'
#!/bin/sh
. /lib/functions.sh
. /lib/functions/block.sh
blkdev=$(dirname $DEVPATH)
if [ "$ACTION" = "add" ] && [ -n "$DEVPATH" ]; then
    dev=$(basename $DEVPATH)
    fstype=$(block info /dev/$dev 2>/dev/null | grep -o 'TYPE="[^"]*"' | cut -d'"' -f2)
    mp="/mnt/$dev"
    mkdir -p "$mp"
    case "$fstype" in
        ntfs|ntfs-3g)
            mount -t ntfs3 -o rw,relatime,uid=0,gid=0,force,iocharset=utf8 /dev/$dev "$mp" 2>/dev/null || \
            ntfs-3g -o rw,relatime,uid=0,gid=0,force,iocharset=utf8 /dev/$dev "$mp" 2>/dev/null || \
            mount -t ntfs -o rw,relatime,uid=0,gid=0,force,iocharset=utf8 /dev/$dev "$mp"
            ;;
        vfat|fat32|fat16)
            mount -t vfat -o rw,relatime,uid=0,gid=0,iocharset=utf8,codepage=936 /dev/$dev "$mp"
            ;;
        exfat)
            mount -t exfat -o rw,relatime,uid=0,gid=0,iocharset=utf8 /dev/$dev "$mp"
            ;;
        ext4|ext3|ext2)
            mount -t $fstype -o rw,relatime /dev/$dev "$mp"
            ;;
    esac
fi
if [ "$ACTION" = "remove" ] && [ -n "$DEVPATH" ]; then
    dev=$(basename $DEVPATH)
    umount -l "/mnt/$dev" 2>/dev/null
fi
EOF
chmod +x files/etc/hotplug.d/block/10-mount
mkdir -p files/etc/config
cat > files/etc/config/fstab << 'EOF'
config global
	option anon_swap '0'
	option anon_mount '1'
	option auto_swap '1'
	option auto_mount '1'
	option delay_root '5'
	option check_fs '0'
EOF
