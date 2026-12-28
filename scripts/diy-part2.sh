#!/bin/bash
# diy-part2: 在 feeds install 之后、copy .config 之前执行
# 工作流调用位置: openwrt/ 目录下
# 主要做: 主机名、IP、版本标识等轻量定制, 不动内核

# 本脚本所在目录 (工作流从 openwrt/ 下以 ../scripts/diy-part2.sh 调用)
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "===== 构建目标确认 ====="
echo "branch: $(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
echo "commit: $(git log -1 --format='%h %s' 2>/dev/null || echo unknown)"
echo "kernel: $(grep -E '^KERNEL_PATCHVER' target/linux/qualcommax/Makefile 2>/dev/null || echo unknown)"

# 1. 默认 LAN IP 改成 192.168.3.3
sed -i 's/192\.168\.1\.1/192.168.3.3/g' package/base-files/files/bin/config_generate
if ! grep -q '192\.168\.3\.3' package/base-files/files/bin/config_generate; then
  echo "ERROR: LAN 默认 IP 192.168.3.3 未生效" >&2; exit 1
fi

# 2. 默认主机名 -> RE-SS-01 (顶栏侧边品牌等取 hostname)
sed -i "s/hostname='[^']*'/hostname='RE-SS-01'/g" package/base-files/files/bin/config_generate
if ! grep -q "hostname='RE-SS-01'" package/base-files/files/bin/config_generate; then
  echo "ERROR: hostname RE-SS-01 未生效" >&2; exit 1
fi

# 3. 固件名 -> NatserverWrt (CONFIG_VERSION_DIST 符号不存在, 改 version.mk 的兜底值;
#    影响镜像文件名前缀 + DISTRIB_ID + openwrt_release 的 %D 显示)
sed -i 's/\$(VERSION_DIST),OpenWrt)/$(VERSION_DIST),NatserverWrt)/' include/version.mk
if ! grep -q '$(VERSION_DIST),NatserverWrt)' include/version.mk; then
  echo "ERROR: VERSION_DIST NatserverWrt 未生效" >&2; exit 1
fi

# 4. 固件版本描述 (LuCI 概览/登录窗口的 Firmware Version)
#    版本号取自工作流 env FW_VERSION (默认 1.0); 本地无该变量时回落 1.0
FWVER="${FW_VERSION:-1.0}"
if [ -f package/base-files/files/etc/openwrt_release ]; then
  # 追加到文件末尾, 覆盖上游模板里 %D/%V 展开出的同名行 (同名变量后者生效)
  echo "DISTRIB_DESCRIPTION='NatserverWrt ${FWVER} RE-SS-01 (honk, snapshot)'" >> package/base-files/files/etc/openwrt_release
  echo "DISTRIB_RELEASE='${FWVER}'" >> package/base-files/files/etc/openwrt_release
fi

# 4. 确认 honk 源码已就位 (diy-part1 从 kenzok8/small 复制 honk + luci-app-honk 到 package/)
for d in package/honk package/luci-app-honk; do
  [ -d "$d" ] || { echo "ERROR: $d 缺失 (diy-part1 从 kenzok8/small 复制失败?)" >&2; exit 1; }
done
echo "OK: honk / luci-app-honk 源码就位 (来源 kenzok8/small)"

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

# ============================================================
# 8. 追加定制 (RE-SS-01): 空密码 / apk 官方源 / 新加坡时区 / NTFS(ntfs3) 挂载
# ============================================================
BF=package/base-files/files
mkdir -p "$BF/etc/uci-defaults" "$BF/etc/apk/repositories.d" "$BF/etc/hotplug.d/block" \
  || { echo "ERROR: 创建 base-files 目录失败" >&2; exit 1; }

# --- 8a. root 密码强制为空 ---
# 出厂 shadow 直接清空 root 密码; uci-defaults 兜底覆盖上游可能预设的默认密码
if [ -f "$BF/etc/shadow" ]; then
  sed -i 's|^root:[^:]*:|root::|' "$BF/etc/shadow"
fi
cat > "$BF/etc/uci-defaults/97-empty-root-password" <<'EOS'
#!/bin/sh
# 强制 root 空密码 (LuCI + SSH 均可空密码登录)
passwd -d root 2>/dev/null || sed -i 's|^root:[^:]*:|root::|' /etc/shadow
uci -q set dropbear.@dropbear[0].PasswordAuth='on'
uci -q set dropbear.@dropbear[0].RootPasswordAuth='on'
uci -q commit dropbear 2>/dev/null
exit 0
EOS
chmod 755 "$BF/etc/uci-defaults/97-empty-root-password"
echo "OK: root 空密码 uci-defaults 已写入"

# --- 8b. apk 软件源 -> 官方 snapshot (aarch64_cortex-a53) ---
cat > "$BF/etc/apk/repositories.d/distfeeds.list" <<'EOS'
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/base/packages.adb
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/luci/packages.adb
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/packages/packages.adb
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/routing/packages.adb
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/telephony/packages.adb
EOS
# 兜底: 开机时再写一次, 兼容 repositories.d 目录式与单文件式两种布局
cat > "$BF/etc/uci-defaults/96-apk-repos" <<'EOS'
#!/bin/sh
if [ -d /etc/apk/repositories.d ]; then
	F=/etc/apk/repositories.d/distfeeds.list
elif [ -e /etc/apk/repositories ]; then
	F=/etc/apk/repositories
else
	F=/etc/apk/repositories.d/distfeeds.list
fi
mkdir -p "$(dirname "$F")"
cat > "$F" <<'REPOS'
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/base/packages.adb
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/luci/packages.adb
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/packages/packages.adb
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/routing/packages.adb
https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/telephony/packages.adb
REPOS
exit 0
EOS
chmod 755 "$BF/etc/uci-defaults/96-apk-repos"
echo "OK: apk 官方源已写入"

# --- 8c. 时区 -> 新加坡 (Asia/Singapore, UTC+8) ---
cat > "$BF/etc/uci-defaults/95-timezone-singapore" <<'EOS'
#!/bin/sh
uci -q set system.@system[0].zonename='Asia/Singapore'
uci -q set system.@system[0].timezone='SGT-8'
uci -q commit system 2>/dev/null
exit 0
EOS
chmod 755 "$BF/etc/uci-defaults/95-timezone-singapore"
echo "OK: 新加坡时区 uci-defaults 已写入"

# --- 8d. NTFS 硬盘 -> ntfs3 固定参数挂载 (中文文件名 + 匿名可读写) ---
cat > "$BF/etc/hotplug.d/block/50-ntfs3-mount" <<'EOS'
#!/bin/sh
# NTFS 分区统一用 ntfs3 驱动挂载:
#   rw,relatime,uid=65534,gid=65534,force,iocharset=utf8
# 解决中文文件名乱码 / 只读 / 权限问题
[ "$ACTION" = "add" ] || exit 0
case "$DEVNAME" in /dev/*) ;; *) exit 0 ;; esac

fs=$(blkid -o value -s TYPE "$DEVNAME" 2>/dev/null)
[ "$fs" = "ntfs" ] || [ "$fs" = "ntfs3" ] || exit 0

OPTS="rw,relatime,uid=65534,gid=65534,force,iocharset=utf8"

# 等 block-mount 自动挂载完成 (最多约 3s), 并记下它用的挂载点
mnt=""
i=0
while [ "$i" -lt 3 ]; do
	mnt=$(awk -v d="$DEVNAME" '$1==d {print $2; exit}' /proc/mounts 2>/dev/null)
	[ -n "$mnt" ] && break
	i=$((i + 1))
	sleep 1
done

# 已挂载 -> 卸载后按参数重挂 (沿用原挂载点); 未挂载 -> 自建挂载点
[ -n "$mnt" ] && umount "$mnt" 2>/dev/null
if [ -z "$mnt" ]; then
	label=$(blkid -o value -s LABEL "$DEVNAME" 2>/dev/null)
	[ -n "$label" ] || label=$(basename "$DEVNAME")
	mnt="/mnt/$label"
fi
mkdir -p "$mnt"

if mount -t ntfs3 -o "$OPTS" "$DEVNAME" "$mnt" 2>/dev/null; then
	logger -t ntfs3 "mounted $DEVNAME -> $mnt ($OPTS)"
else
	logger -t ntfs3 "ntfs3 mount failed: $DEVNAME"
fi
exit 0
EOS
chmod 755 "$BF/etc/hotplug.d/block/50-ntfs3-mount"

# 官方默认 anon_mount=0 (不自动挂 U 盘), 打开它
cat > "$BF/etc/uci-defaults/94-anon-mount" <<'EOS'
#!/bin/sh
uci -q set fstab.@global[0].anon_mount='1'
uci -q commit fstab 2>/dev/null
exit 0
EOS
chmod 755 "$BF/etc/uci-defaults/94-anon-mount"
echo "OK: NTFS(ntfs3) 挂载脚本 + 自动挂载已写入"

# --- 8e. dllkids 第三方软件源 (开箱即用, 无需再跑一键脚本) ---
# 对应官方一键脚本: wget -qO- https://down.dllkids.xyz/openwrt-feed/openwrt-feed-setup.sh | sh
# 该脚本在 apk 系统上做的事: 把 ECDSA 公钥装到 /etc/apk/keys/ + 写源到
# /etc/apk/repositories.d/customfeeds.list。这里直接把结果烘进固件, 刷完机在
# LuCI「软件包」里刷新(或 apk update)即可直接装, 不用再联网跑那个脚本。
# 源目录: 25.12 (apk-tools v3 对应线) / aarch64_cortex-a53 (本机架构)。
mkdir -p "$BF/etc/apk/keys"
cat > "$BF/etc/apk/keys/dllkids-feed.pub.pem" <<'EOS'
-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEwTKjlQgSu4H+uwQt5PlHsFsxMehB
JVXQOIgHzb6TOgvxY6nhY+e9SDWguPidN9V1o/6INgP/KT+yNvZo6ArTtg==
-----END PUBLIC KEY-----
EOS
chmod 644 "$BF/etc/apk/keys/dllkids-feed.pub.pem"
cat > "$BF/etc/apk/repositories.d/customfeeds.list" <<'EOS'
https://down.dllkids.xyz/openwrt-feed/25.12/aarch64_cortex-a53/packages.adb
EOS
# 兜底: 开机再写一次 (兼容单文件式 repositories 布局)
cat > "$BF/etc/uci-defaults/92-dllkids-feed" <<'EOS'
#!/bin/sh
mkdir -p /etc/apk/keys
if [ ! -f /etc/apk/keys/dllkids-feed.pub.pem ]; then
	cat > /etc/apk/keys/dllkids-feed.pub.pem <<'KEY'
-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEwTKjlQgSu4H+uwQt5PlHsFsxMehB
JVXQOIgHzb6TOgvxY6nhY+e9SDWguPidN9V1o/6INgP/KT+yNvZo6ArTtg==
-----END PUBLIC KEY-----
KEY
	chmod 644 /etc/apk/keys/dllkids-feed.pub.pem
fi
LINE="https://down.dllkids.xyz/openwrt-feed/25.12/aarch64_cortex-a53/packages.adb"
F=/etc/apk/repositories.d/customfeeds.list
mkdir -p "$(dirname "$F")"
grep -qF "$LINE" "$F" 2>/dev/null || echo "$LINE" >> "$F"
exit 0
EOS
chmod 755 "$BF/etc/uci-defaults/92-dllkids-feed"
echo "OK: dllkids 源 + ECDSA 公钥已写入"

# --- 8f. LuCI 菜单缓存刷新 (修复内置 Lua 应用「已安装但无面板」) ---
# 内置在固件里的 luci 包不会执行 luci.mk 自动生成的 postinst, 首次开机时
# /tmp/luci-indexcache 可能不含该应用 -> 表现为「软件包里显示已安装, 但菜单里没有」;
# 卸载重装会触发 postinst (rm /tmp/luci-indexcache* + rpcd reload) 才出现。
# 这里在开机后做同样的动作, 让 luci-app-unishare 之类开箱即有面板。
cat > "$BF/etc/uci-defaults/93-luci-menu-refresh" <<'EOS'
#!/bin/sh
# 复刻 luci.mk postinst: 清菜单索引缓存 + 重载 rpcd/uhttpd
rm -f /tmp/luci-indexcache* 2>/dev/null
rm -rf /tmp/luci-modulecache 2>/dev/null
/etc/init.d/rpcd reload 2>/dev/null
/etc/init.d/uhttpd restart 2>/dev/null
# 有些主题/组件会在开机早期就生成一次索引, 再延迟清一次确保干净
( sleep 45
  rm -f /tmp/luci-indexcache* 2>/dev/null
  rm -rf /tmp/luci-modulecache 2>/dev/null
  /etc/init.d/rpcd reload 2>/dev/null
  /etc/init.d/uhttpd restart 2>/dev/null ) >/dev/null 2>&1 &
exit 0
EOS
chmod 755 "$BF/etc/uci-defaults/93-luci-menu-refresh"
echo "OK: LuCI 菜单缓存刷新脚本已写入"

# --- 8g. NSS Wi-Fi offload 默认关闭 (与 honk 互斥) ---
# NSS 硬件 offload 会把已建立的转发流绕开 Linux 数据面, honk 的 eBPF 透明代理就看不到
# 这些连接了。所以默认关掉 (honk 开箱即用); 想要硬件加速时:
#   uci set nss-wifi.general.offload='1'; uci commit nss-wifi; reboot
# 注意: 一开加速, honk 对被卸载的流即失效 (二者架构互斥)。
cat > "$BF/etc/uci-defaults/91-nss-wifi-offload-off" <<'EOS'
#!/bin/sh
# 只在装了 nss-wifi 包时生效 (否则 /etc/config/nss-wifi 不存在)
[ -f /etc/config/nss-wifi ] || exit 0
uci -q set nss-wifi.general.offload='0'
uci -q set nss-wifi.general.firmware='12.5'
uci -q commit nss-wifi 2>/dev/null
exit 0
EOS
chmod 755 "$BF/etc/uci-defaults/91-nss-wifi-offload-off"
echo "OK: NSS offload 默认关闭 (honk 优先) 已写入"

# 校验落盘
for f in \
  "$BF/etc/uci-defaults/97-empty-root-password" \
  "$BF/etc/uci-defaults/96-apk-repos" \
  "$BF/etc/uci-defaults/95-timezone-singapore" \
  "$BF/etc/uci-defaults/94-anon-mount" \
  "$BF/etc/uci-defaults/93-luci-menu-refresh" \
  "$BF/etc/uci-defaults/92-dllkids-feed" \
  "$BF/etc/uci-defaults/91-nss-wifi-offload-off" \
  "$BF/etc/hotplug.d/block/50-ntfs3-mount" \
  "$BF/etc/apk/repositories.d/distfeeds.list" \
  "$BF/etc/apk/repositories.d/customfeeds.list" \
  "$BF/etc/apk/keys/dllkids-feed.pub.pem" ; do
  [ -f "$f" ] || { echo "ERROR: $f 缺失" >&2; exit 1; }
done
echo "OK: 追加定制文件全部就位"

# unishare 三件套必须就位 (diy-part1 从 xcz-ns/OpenWrt-Packages 克隆)
for d in package/luci-app-unishare package/unishare package/webdav2; do
  [ -d "$d" ] || { echo "ERROR: $d 缺失 (diy-part1 克隆失败?)" >&2; exit 1; }
done
echo "OK: luci-app-unishare / unishare / webdav2 源码就位"

# ============================================================
# 9. NSS (Qualcomm Network Subsystem) Wi-Fi 数据面卸载 —— 实验性硬移植 (默认关闭)
# ============================================================
# 平台现实:
#   - 有线转发/NAT 的硬件卸载在 openwrt main(内核6.18) 里已经叫 PPE (qca_ppe),
#     本树(继承 main) 已自带 0951~0956 等补丁, 不需要移植;
#   - 厂商老 NSS 栈(qca-nss-drv/ECM/NSS qdisc) 作者已归档, 不再进镜像。
# 这里移植的是 "NSS Wi-Fi 系列" —— 让 SoC 的 Wi-Fi 数据面跑在 NSS 核上。
# 源树: JuliusBairaktaris/openwrt-ppe-nss (branch ppe-nss), 明确支持 jdcloud_re-ss-01。
#
# ⚠ 默认关闭 (workflow env ENABLE_NSS=0)。原因: 一个能真正*跑起来*的 Wi-Fi NSS 卸载,
#   除 mac80211 补丁外还必须带上 ppe-nss 的内核 dts/时钟补丁 (0918/0919 使能 NSS 时钟,
#   0145/0147/0148 uniphy/CMN-PLL, 以及 ipq6018-ess.dtsi 覆盖)。这些补丁与 fanchmwrt
#   自己的 qualcommax 补丁大量重叠, 属内核移植范畴, 不是本 wrapper 能可靠完成的。
#   本段只搬了 mac80211 半套 + 驱动/DTB 覆盖, 所以要么在 DTB/驱动编译阶段失败, 要么
#   编出来 NSS 也起不来 (时钟没使能)。故仅作实验路径保留, 置 ENABLE_NSS=1 才执行。
#
# 搬运内容 (build 时 clone 源树后复制, 保证内容精确、可随上游更新):
#   - package/kernel/nss-wifi-drv                      (NSS 固件主机驱动, GPL-2.0)
#   - package/kernel/mac80211/patches/nss-wifi         (ath11k/mac80211 交接给 NSS)
#   - mac80211 的 subsys/ 与 ath11k/ 补丁目录 (用 ppe-nss 的替换, 见 step 2b 说明)
#   - target/.../files/drivers/net/ethernet + pcs     (qca_edma/qca_ppe/uniphy 覆盖)
#   - target/.../files/arch/arm64/boot/dts/qcom/ipq6018-nss.dtsi   (NSS 设备树节点)
#   - dts/ipq6000-re-ss-01.dts 加一行 #include "ipq6018-nss.dtsi"
# 已知残余风险: step 3 会用 ppe-nss 的驱动覆盖本树 (经 0951~0953 补丁带入) 自有的
#   qca_edma/qca_ppe/uniphy —— 若与 6.18 内核 API 不合, 可能编译失败或影响有线网。
if [ "${ENABLE_NSS:-0}" = "1" ]; then
  echo "===== 移植 NSS (Wi-Fi 数据面卸载) ====="
  NSS_TREE=/tmp/ppe-nss-src
  rm -rf "$NSS_TREE"
  if git clone --depth 1 -b ppe-nss https://github.com/JuliusBairaktaris/openwrt-ppe-nss.git "$NSS_TREE"; then
    # 1) NSS 固件主机驱动包
    rm -rf package/kernel/nss-wifi-drv
    cp -r "$NSS_TREE/package/kernel/nss-wifi-drv" package/kernel/
    # 2) mac80211/ath11k 的 nss-wifi 补丁
    mkdir -p package/kernel/mac80211/patches
    rm -rf package/kernel/mac80211/patches/nss-wifi
    cp -r "$NSS_TREE/package/kernel/mac80211/patches/nss-wifi" package/kernel/mac80211/patches/
    # 2b) 用 ppe-nss 的 subsys/ 与 ath11k/ 补丁目录 *替换* fanchmwrt 的。
    #     nss-wifi 补丁建立在这两套之上: 它们先往 include/net/mac80211.h 加
    #     IEEE80211_HW_* 标志、往 ath11k mac.c/wmi.c 加 NSS 交接上下文。
    #     只叠 nss-wifi 会在 fanchmwrt 较老的上下文上 reject (实测 31 个里 6 个 hunk)。
    #     build/ 目录保持 fanchmwrt 原样 —— 那是 kernel 6.18 的 backports 兼容层,
    #     ppe-nss 的是给 kernel 7.3 的, 不能换 (换了会与 6.18 不兼容)。
    for d in subsys ath11k; do
      rm -rf "package/kernel/mac80211/patches/$d"
      cp -r "$NSS_TREE/package/kernel/mac80211/patches/$d" "package/kernel/mac80211/patches/"
    done
    # 3) qca_edma/qca_ppe/uniphy 驱动覆盖 (整目录合并)
    for d in drivers/net/ethernet drivers/net/pcs; do
      mkdir -p "target/linux/qualcommax/files/$d"
      cp -r "$NSS_TREE/target/linux/qualcommax/files/$d/." "target/linux/qualcommax/files/$d/"
    done
    # 4) NSS 设备树节点
    mkdir -p target/linux/qualcommax/files/arch/arm64/boot/dts/qcom
    cp -f "$NSS_TREE/target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq6018-nss.dtsi" \
          target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/
    # 5) RE-SS-01 dts 引用 NSS 节点 (插在 ipq6018-512m.dtsi 之后, 与上游一致; 幂等)
    DTS=target/linux/qualcommax/dts/ipq6000-re-ss-01.dts
    if [ -f "$DTS" ] && ! grep -q 'ipq6018-nss.dtsi' "$DTS"; then
      sed -i 's|^#include "ipq6018-512m.dtsi"$|#include "ipq6018-512m.dtsi"\n#include "ipq6018-nss.dtsi"|' "$DTS"
    fi
    rm -rf "$NSS_TREE"
  else
    echo "ERROR: 克隆 openwrt-ppe-nss 失败 (网络?)" >&2
    exit 1
  fi
  # 6) 给 mac80211 注入 NSS 钩子: 定义 CONFIG_ATH11K_NSS_WIFI + 接入 nss-wifi 补丁目录。
  #    只加 NSS 相关那几处, 不碰 fanchmwrt 与 ppe-nss 之间的其它漂移 (详见脚本内注释)。
  python3 "$SELF_DIR/nss-mac80211-patch.py" . \
    || { echo "ERROR: mac80211 NSS 钩子注入失败" >&2; exit 1; }
  # 落盘校验
  for f in \
    package/kernel/nss-wifi-drv/Makefile \
    package/kernel/mac80211/patches/nss-wifi/900-ath11k-describe-the-data-path-rings-to-the-NSS-firmware.patch \
    package/kernel/mac80211/patches/subsys \
    package/kernel/mac80211/patches/ath11k \
    target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq6018-nss.dtsi ; do
    [ -e "$f" ] || { echo "ERROR: NSS 移植缺文件: $f" >&2; exit 1; }
  done
  grep -q 'config ATH11K_NSS_WIFI' package/kernel/mac80211/ath.mk \
    || { echo "ERROR: ath.mk 未定义 CONFIG_ATH11K_NSS_WIFI" >&2; exit 1; }
  grep -q 'PATCH_DIR)/nss-wifi' package/kernel/mac80211/Makefile \
    || { echo "ERROR: mac80211 Makefile 未接入 nss-wifi 补丁目录" >&2; exit 1; }
  grep -q 'ipq6018-nss.dtsi' target/linux/qualcommax/dts/ipq6000-re-ss-01.dts \
    || { echo "ERROR: RE-SS-01 dts 未引用 ipq6018-nss.dtsi" >&2; exit 1; }
  echo "OK: NSS (Wi-Fi 数据面卸载) 源码已移植"
else
  echo "SKIP: ENABLE_NSS != 1, 跳过 NSS 移植 (honk 固件不受影响)"
fi

# ============================================================
# 10. Docker (dockerd + luci-app-dockerman) —— 仅 enable_dockerman 勾选时
# ============================================================
# 包与内核符号由 config/re-ss-01-docker.config 追加到 .config (见 build.yml);
# 这里只做「首次开机配置」+ 源码落盘校验。
# 关键兼容处理:
#   - 内置在固件里的包不会跑 postinst, 故 luci-app-dockerman 的 uci 配置
#     (dockerd.dockerman.*) 与 dockerd 的全局配置在此用 uci-defaults 补上;
#   - 数据目录用 dockerd init 的默认 /opt/docker (eMMC 的 overlay, 持久);
#   - 默认不自动启动 dockerd (512M 内存机器省着点), 由用户在 LuCI 手动启停。
DOCKER_ON=0
case "$(echo "${ENABLE_DOCKERMAN:-0}" | tr 'A-Z' 'a-z')" in 1|true|yes|on) DOCKER_ON=1;; esac
if [ "$DOCKER_ON" = "1" ]; then
  echo "===== 写入 Docker 首次开机配置 ====="
  cat > "$BF/etc/uci-defaults/90-docker-setup" <<'EOS'
#!/bin/sh
# Docker 首次开机配置
# 复刻 dockerd init 默认 + luci-app-dockerman 的 postinst (内置包不跑 postinst)

# 1) 数据目录 (dockerd init 默认 /opt/docker, 落在 eMMC 的 overlay 上, 持久)
mkdir -p /opt/docker
# 若 /opt 落在 tmpfs(内存) 给出提示 —— 真实使用请把 eMMC/USB 分区挂到 /opt
if grep -qE '[[:space:]]/opt[[:space:]].*[[:space:]]tmpfs[[:space:]]' /proc/mounts 2>/dev/null; then
	logger -t docker "WARN: /opt 在 tmpfs(内存) 上, Docker 数据不持久; 请挂载外部存储到 /opt"
fi

# 2) dockerd 全局配置 (uci -> /tmp/dockerd/daemon.json, 由 init 生成)
touch /etc/config/dockerd
uci -q set dockerd.globals.data_root='/opt/docker'
uci -q set dockerd.globals.storage_driver='overlay2'
uci -q set dockerd.globals.iptables='1'
uci -q set dockerd.globals.log_level='warn'

# 3) luci-app-dockerman 面板所需 uci 段 (复刻其 postinst)
uci -q set dockerd.dockerman=dockerman
uci -q set dockerd.dockerman.socket_path='/var/run/docker.sock'
uci -q set dockerd.dockerman.status_path='/tmp/.docker_action_status'
uci -q set dockerd.dockerman.debug='false'
uci -q set dockerd.dockerman.debug_path='/tmp/.docker_debug'
uci -q set dockerd.dockerman.remote_port='2375'
uci -q set dockerd.dockerman.remote_endpoint='0'
uci -q del_list dockerd.dockerman.ac_allowed_interface='br-lan' 2>/dev/null
uci -q add_list dockerd.dockerman.ac_allowed_interface='br-lan'
uci -q commit dockerd 2>/dev/null

# 4) 默认不自动启动 dockerd (省内存)。需要时在 LuCI「Docker」页点启动, 或:
#      /etc/init.d/dockerd enable && /etc/init.d/dockerd start
exit 0
EOS
  chmod 755 "$BF/etc/uci-defaults/90-docker-setup"
  echo "OK: Docker 首次开机配置 (90-docker-setup) 已写入"

  # 源码落盘校验 (diy-part1 从 lisaac 克隆)
  for d in package/luci-app-dockerman package/luci-lib-docker; do
    [ -d "$d" ] || { echo "ERROR: $d 缺失 (diy-part1 克隆失败?)" >&2; exit 1; }
  done
  [ -f "$BF/etc/uci-defaults/90-docker-setup" ] || { echo "ERROR: 90-docker-setup 缺失" >&2; exit 1; }
  echo "OK: Docker 面板源码 + uci-defaults 就位"
else
  echo "SKIP: Docker 未勾选 (enable_dockerman), 不加 docker 包与配置"
fi

echo "diy-part2 done"
