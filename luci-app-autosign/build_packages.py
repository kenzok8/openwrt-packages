#!/usr/bin/env python3
import hashlib
import io
import json
import os
import sys
import tarfile
import time

if sys.stdout.encoding != 'utf-8':
    try:
        sys.stdout.reconfigure(encoding='utf-8')
    except Exception:
        pass

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.join(BASE_DIR, "root")
DIST_DIR = os.path.join(BASE_DIR, "dist")
CURRENT_TIME = int(time.time())
VERSION = "1.5.0"
PKG_RELEASE = "1"
MAINTAINER = "shamisen-dev"
REPO_URL = "https://github.com/shamisen-dev/luci-app-autosign"

FILES = [
    "etc/config/autosign",
    "etc/init.d/autosign",
    "usr/share/autosign/autosign.sh",
    "usr/share/luci/menu.d/luci-app-autosign.json",
    "usr/share/rpcd/acl.d/luci-app-autosign.json",
    "www/luci-static/resources/view/autosign/tasks_150.js",
    "www/luci-static/resources/view/autosign/templates_150.json",
]

CLEAN_OLD_VIEWS = (
    "rm -f /www/luci-static/resources/view/autosign/tasks.js "
    "/www/luci-static/resources/view/autosign/tasks_120.js "
    "/www/luci-static/resources/view/autosign/tasks_130.js "
    "/www/luci-static/resources/view/autosign/tasks_140.js 2>/dev/null"
)

POSTINST = f"""#!/bin/sh
chmod +x /etc/init.d/autosign
chmod +x /usr/share/autosign/autosign.sh
/etc/init.d/autosign enable
/etc/init.d/autosign reload
{CLEAN_OLD_VIEWS}
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
/etc/init.d/rpcd reload 2>/dev/null || /etc/init.d/rpcd restart 2>/dev/null
exit 0
"""

PRERM = """#!/bin/sh
/etc/init.d/autosign stop
/etc/init.d/autosign disable
exit 0
"""

POSTRM = """#!/bin/sh
rm -f /var/log/autosign.log /tmp/autosign_status.txt
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
/etc/init.d/rpcd reload 2>/dev/null || /etc/init.d/rpcd restart 2>/dev/null
exit 0
"""


def minify_js(src: str) -> str:
    """安全压缩 JS：去除注释与多余空白，保留字符串/正则与必要换行以避免 ASI 风险。"""
    out = []
    n = len(src)
    i = 0
    prev_sig = ""
    regex_prev = set("=(:,[!&|?{};\n")
    punct_no_space = set("{}()[];,:?=&|!<>+-*/")

    while i < n:
        ch = src[i]
        nxt = src[i + 1] if i + 1 < n else ""

        if ch in ("'", '"'):
            q = ch
            buf = [ch]
            i += 1
            while i < n:
                c = src[i]
                buf.append(c)
                if c == "\\" and i + 1 < n:
                    i += 1
                    buf.append(src[i])
                elif c == q:
                    i += 1
                    break
                i += 1
            out.append("".join(buf))
            prev_sig = q
            continue

        if ch == "/" and nxt == "/":
            i += 2
            while i < n and src[i] != "\n":
                i += 1
            continue

        if ch == "/" and nxt == "*":
            i += 2
            while i + 1 < n and not (src[i] == "*" and src[i + 1] == "/"):
                i += 1
            i += 2
            continue

        if ch == "/" and (not prev_sig or prev_sig in regex_prev):
            buf = [ch]
            i += 1
            in_class = False
            while i < n:
                c = src[i]
                buf.append(c)
                if c == "\\" and i + 1 < n:
                    i += 1
                    buf.append(src[i])
                elif c == "[":
                    in_class = True
                elif c == "]":
                    in_class = False
                elif c == "/" and not in_class:
                    i += 1
                    while i < n and src[i].isalpha():
                        buf.append(src[i])
                        i += 1
                    break
                i += 1
            out.append("".join(buf))
            prev_sig = "/"
            continue

        if ch in (" ", "\t"):
            while i < n and src[i] in (" ", "\t"):
                i += 1
            nxt_non = src[i] if i < n else ""
            if prev_sig and nxt_non and prev_sig not in punct_no_space and nxt_non not in punct_no_space and nxt_non != "\n":
                out.append(" ")
            continue

        out.append(ch)
        if not ch.isspace():
            prev_sig = ch
        elif ch == "\n":
            prev_sig = "\n"
        i += 1

    # 去除空行，并在安全分隔符后合并行以进一步减小体积
    join_after = set("{;,([:=?&|")
    merged = []
    for line in "".join(out).splitlines():
        s = line.strip()
        if not s:
            continue
        if merged and merged[-1][-1] in join_after and not s.startswith("'require "):
            merged[-1] += s
        else:
            merged.append(s)
    return "\n".join(merged) + "\n"


def minify_sh(src: str) -> str:
    """安全精简 Shell 脚本：准确追踪单/双引号与转义状态，去除独立注释、空行与前导缩进。"""
    lines = src.splitlines()
    out = []
    in_single = False
    in_double = False
    for idx, line in enumerate(lines):
        if idx == 0 and line.startswith("#!"):
            out.append(line)
            continue
        stripped = line.strip()
        if not in_single and not in_double:
            if not stripped or stripped.startswith("#"):
                continue
            out.append(stripped)
        else:
            out.append(line.rstrip())
        # 逐字符追踪单/双引号与反斜杠转义，避免 \' 或双引号内 ' 误翻转状态
        i = 0
        n = len(line)
        while i < n:
            ch = line[i]
            if in_single:
                if ch == "'":
                    in_single = False
            elif in_double:
                if ch == "\\" and i + 1 < n:
                    i += 1
                elif ch == '"':
                    in_double = False
            else:
                if ch == "\\" and i + 1 < n:
                    i += 1
                elif ch == "'":
                    in_single = True
                elif ch == '"':
                    in_double = True
                elif ch == "#" and (i == 0 or line[i - 1] in (" ", "\t", ";")):
                    break
            i += 1
    return "\n".join(out) + "\n"


def read_package_file(rel_path: str) -> bytes:
    full_path = os.path.join(ROOT_DIR, rel_path.replace("/", os.sep))
    with open(full_path, "rb") as f:
        raw = f.read().replace(b"\r\n", b"\n")
    if rel_path.endswith(".js"):
        return minify_js(raw.decode("utf-8")).encode("utf-8")
    if rel_path.endswith(".json"):
        return json.dumps(json.loads(raw.decode("utf-8")), ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if rel_path.endswith(".sh") or rel_path.startswith("etc/init.d/"):
        return minify_sh(raw.decode("utf-8")).encode("utf-8")
    return raw


def add_tar_file(tar, name, data, mode):
    info = tarfile.TarInfo(name=name)
    info.size = len(data)
    info.mtime = CURRENT_TIME
    info.mode = mode
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.type = tarfile.REGTYPE
    tar.addfile(info, io.BytesIO(data))


def add_tar_dir(tar, name):
    info = tarfile.TarInfo(name=name)
    info.mtime = CURRENT_TIME
    info.mode = 0o755
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.type = tarfile.DIRTYPE
    tar.addfile(info)


def build_payload_targz(prefix=""):
    buf = io.BytesIO()
    uncompressed_size = 0
    with tarfile.open(fileobj=buf, mode="w:gz", format=tarfile.USTAR_FORMAT, compresslevel=9) as tar:
        if prefix == "./":
            add_tar_dir(tar, ".")
        dirs_added = set()
        for rel_path in FILES:
            parts = rel_path.split("/")
            for i in range(1, len(parts)):
                dpath = prefix + "/".join(parts[:i])
                if dpath not in dirs_added:
                    dirs_added.add(dpath)
                    add_tar_dir(tar, dpath)

            data = read_package_file(rel_path)
            uncompressed_size += len(data)
            mode = 0o755 if (rel_path.startswith("etc/init.d/") or rel_path.endswith(".sh")) else 0o644
            add_tar_file(tar, prefix + rel_path, data, mode)
    return buf.getvalue(), uncompressed_size


def build_run(out_path):
    payload_gz, _ = build_payload_targz(prefix="")
    header = f"""#!/bin/sh
# luci-app-autosign {VERSION}-{PKG_RELEASE} (compressed self-extracting installer)

ACTION="${{1:-install}}"

do_install() {{
    echo "正在安装 luci-app-autosign {VERSION}..."
    TMP_DIR="/tmp/autosign_inst.$$"
    mkdir -p "$TMP_DIR"
    ARCHIVE_LINE=$(awk '/^__ARCHIVE_BELOW__$/{{print NR + 1; exit 0;}}' "$0")
    if [ -z "$ARCHIVE_LINE" ]; then
        echo "安装包损坏，无法定位数据段。"
        rm -rf "$TMP_DIR"
        exit 1
    fi
    tail -n +"$ARCHIVE_LINE" "$0" | tar -xzf - -C "$TMP_DIR" || {{
        echo "解压安装包失败。"
        rm -rf "$TMP_DIR"
        exit 1
    }}

    mkdir -p /etc/config /etc/init.d /usr/share/autosign \\
        /usr/share/luci/menu.d /usr/share/rpcd/acl.d \\
        /www/luci-static/resources/view/autosign

    if [ ! -f /etc/config/autosign ] && [ -f "$TMP_DIR/etc/config/autosign" ]; then
        cp -f "$TMP_DIR/etc/config/autosign" /etc/config/autosign
    fi
    cp -f "$TMP_DIR/etc/init.d/autosign" /etc/init.d/autosign
    cp -f "$TMP_DIR/usr/share/autosign/autosign.sh" /usr/share/autosign/autosign.sh
    cp -f "$TMP_DIR/usr/share/luci/menu.d/luci-app-autosign.json" /usr/share/luci/menu.d/luci-app-autosign.json
    cp -f "$TMP_DIR/usr/share/rpcd/acl.d/luci-app-autosign.json" /usr/share/rpcd/acl.d/luci-app-autosign.json
    cp -f "$TMP_DIR/www/luci-static/resources/view/autosign/tasks_150.js" /www/luci-static/resources/view/autosign/tasks_150.js
    cp -f "$TMP_DIR/www/luci-static/resources/view/autosign/templates_150.json" /www/luci-static/resources/view/autosign/templates_150.json
    rm -rf "$TMP_DIR"

    chmod 755 /etc/init.d/autosign /usr/share/autosign/autosign.sh
    {CLEAN_OLD_VIEWS}
    /etc/init.d/autosign enable
    /etc/init.d/autosign reload
    rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
    /etc/init.d/rpcd restart 2>/dev/null
    echo "安装完成，刷新页面后在「服务 -> 定时签到」中配置。"
    exit 0
}}

do_uninstall() {{
    echo "正在卸载 luci-app-autosign..."
    /etc/init.d/autosign stop 2>/dev/null
    /etc/init.d/autosign disable 2>/dev/null
    sed -i '/autosign.sh/d' /etc/crontabs/root 2>/dev/null
    rm -f /usr/share/autosign/autosign.sh
    rmdir /usr/share/autosign 2>/dev/null || true
    rm -rf /www/luci-static/resources/view/autosign
    rm -f /usr/share/luci/menu.d/luci-app-autosign.json \\
          /usr/share/rpcd/acl.d/luci-app-autosign.json \\
          /etc/init.d/autosign /etc/config/autosign \\
          /var/log/autosign.log /tmp/autosign_status.txt
    rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
    /etc/init.d/rpcd restart 2>/dev/null
    echo "卸载完成。"
    exit 0
}}

case "$ACTION" in
    install|dotrun|run|"")
        do_install
        ;;
    uninstall|remove)
        do_uninstall
        ;;
    *)
        echo "Usage: $0 [install|uninstall]"
        exit 1
        ;;
esac
exit 0
__ARCHIVE_BELOW__
"""
    with open(out_path, "wb") as f:
        f.write(header.encode("utf-8"))
        f.write(payload_gz)


def build_apk(out_path, arch="aarch64"):
    data_tar, uncompressed_size = build_payload_targz(prefix="")
    data_hash = hashlib.sha256(data_tar).hexdigest()

    pkginfo = (
        f"pkgname = luci-app-autosign\n"
        f"pkgver = {VERSION}-r{PKG_RELEASE}\n"
        f"pkgdesc = Scheduled HTTP and script check-in plugin for OpenWrt LuCI\n"
        f"url = {REPO_URL}\n"
        f"builddate = {CURRENT_TIME}\n"
        f"packager = {MAINTAINER}\n"
        f"size = {uncompressed_size}\n"
        f"arch = {arch}\n"
        f"origin = luci-app-autosign\n"
        f"license = Apache-2.0\n"
        f"datahash = {data_hash}\n"
    ).encode("utf-8")

    ctrl_buf = io.BytesIO()
    with tarfile.open(fileobj=ctrl_buf, mode="w:gz", format=tarfile.USTAR_FORMAT, compresslevel=9) as tar:
        add_tar_file(tar, ".PKGINFO", pkginfo, 0o644)
        for name, script in ((".post-install", POSTINST), (".pre-deinstall", PRERM), (".post-deinstall", POSTRM)):
            add_tar_file(tar, name, script.replace("\r\n", "\n").encode("utf-8"), 0o755)

    with open(out_path, "wb") as f:
        f.write(ctrl_buf.getvalue())
        f.write(data_tar)


def build_ipk(out_path, arch="all"):
    control_text = (
        f"Package: luci-app-autosign\n"
        f"Version: {VERSION}-{PKG_RELEASE}\n"
        f"Depends: libc, curl\n"
        f"Architecture: {arch}\n"
        f"Section: luci\n"
        f"Category: LuCI\n"
        f"Title: LuCI support for AutoSign\n"
        f"Maintainer: {MAINTAINER}\n"
        f"Description: Scheduled HTTP and script check-in plugin for OpenWrt LuCI.\n"
    )

    ctrl_buf = io.BytesIO()
    with tarfile.open(fileobj=ctrl_buf, mode="w:gz", format=tarfile.USTAR_FORMAT, compresslevel=9) as tar:
        add_tar_file(tar, "./control", control_text.encode("utf-8"), 0o644)
        for name, script in (("postinst", POSTINST), ("prerm", PRERM), ("postrm", POSTRM)):
            add_tar_file(tar, f"./{name}", script.replace("\r\n", "\n").encode("utf-8"), 0o755)

    data_tar, _ = build_payload_targz(prefix="./")

    members = [
        ("debian-binary", b"2.0\n", 0o100644),
        ("control.tar.gz", ctrl_buf.getvalue(), 0o100644),
        ("data.tar.gz", data_tar, 0o100644),
    ]
    with open(out_path, "wb") as f:
        f.write(b"!<arch>\n")
        for name, data, mode in members:
            header = (
                f"{name:<16}{CURRENT_TIME:<12}0     0     "
                f"{oct(mode)[2:]:<8}{len(data):<10}\x60\n"
            ).encode("ascii")
            f.write(header)
            f.write(data)
            if len(data) % 2 != 0:
                f.write(b"\n")


def main():
    os.makedirs(DIST_DIR, exist_ok=True)

    run_path = os.path.join(DIST_DIR, f"luci-app-autosign-{VERSION}.run")
    apk_path = os.path.join(DIST_DIR, f"luci-app-autosign-{VERSION}-r{PKG_RELEASE}.apk")
    ipk_path = os.path.join(DIST_DIR, f"luci-app-autosign_{VERSION}-{PKG_RELEASE}_all.ipk")

    raw_js_size = os.path.getsize(os.path.join(ROOT_DIR, "www", "luci-static", "resources", "view", "autosign", "tasks_150.js"))
    min_js_size = len(read_package_file("www/luci-static/resources/view/autosign/tasks_150.js"))
    raw_sh_size = os.path.getsize(os.path.join(ROOT_DIR, "usr", "share", "autosign", "autosign.sh"))
    min_sh_size = len(read_package_file("usr/share/autosign/autosign.sh"))
    print(f"JS minified: {raw_js_size} -> {min_js_size} bytes (-{(raw_js_size - min_js_size) * 100 // raw_js_size}%)")
    print(f"SH compacted: {raw_sh_size} -> {min_sh_size} bytes (-{(raw_sh_size - min_sh_size) * 100 // raw_sh_size}%)")

    build_run(run_path)
    build_apk(apk_path)
    build_ipk(ipk_path)

    for path in (run_path, apk_path, ipk_path):
        print(f"Built {os.path.relpath(path, BASE_DIR)} ({os.path.getsize(path)} bytes)")


if __name__ == "__main__":
    main()
