# 开发与踩坑笔记（v1.2.0 实战总结）

本文档记录 `luci-app-autosign` 在 v1.2.0 功能迭代与 OpenWrt / GL.iNet 真机部署过程中遇到的典型问题、根因分析与最佳实践，供后续版本开发与维护参考。

---

## 1. OpenWrt LuCI 插件升级后浏览器仍显示旧界面（核心踩坑）

### 现象
将新版插件覆盖安装到路由器（如 GL-MT3600BE / OpenWrt 23.05+）后，路由器端 `tasks.js` 文件与 HTTP 返回内容均已确认更新，但浏览器访问 LuCI 页面依然停留在旧版本（甚至跨版本停留在 v1.0.0）。

### 根因
1. **静态 JS 强缓存**：`uhttpd` 返回 `/luci-static/resources/view/.../*.js` 时默认不带 `Cache-Control: no-cache`，仅带 `Last-Modified` 和 `ETag`。浏览器对 LuCI 通过 `L.require()` 动态 `fetch` 的视图 JS 会触发启发式磁盘缓存，普通刷新甚至部分情况下的 `F5` 都不会重新拉取。
2. **版本号不随插件更新**：LuCI 拼接在 JS 后的 `?v=<resource_version>` 来自固件编译时间，单独升级插件不会改变该参数。
3. **菜单缓存文件名变化**：OpenWrt 23.05+ / 24.10+ 的菜单索引缓存文件带随机哈希后缀（如 `/tmp/luci-indexcache.d9e3d597.json`），安装脚本中若只写 `rm -f /tmp/luci-indexcache` 会漏清。

### 解决方案
- **视图文件带版本号**：前端有变更发版时，将视图 JS 命名为带版本号的路径（如 `tasks_120.js`），同步更新 `root/usr/share/luci/menu.d/luci-app-autosign.json` 中的 `"path"`，并在安装脚本中清理旧版本视图文件。由于菜单渲染由服务端直接输出新路径，浏览器会立即拉取新 URL，彻底绕开旧缓存。
- **通配符清理 LuCI 缓存**：安装、卸载及 `uci-defaults` 脚本中统一使用：
  ```sh
  rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
  ```

---

## 2. BusyBox / POSIX Shell 与 `awk` 陷阱

### 2.1 `awk -v` 二次解析反斜杠导致 JSON 损坏
- **问题**：实现自定义 Webhook 模板替换时，若通过 `awk -v t="$j_title"` 传入已经 JSON 转义的字符串（包含 `\"`、`\n`），`awk` 会对 `-v` 参数做转义解析，把 `\"` 还原为 `"`、把 `\n` 变成真实换行，直接破坏 JSON 结构。
- **解决**：改用环境变量传入并在 `BEGIN` 块读取 `ENVIRON`（`ENVIRON` 不会解析反斜杠）：
  ```sh
  printf '%s' "$tmpl" | T="$j_title" C="$j_content" awk '
  BEGIN { t = ENVIRON["T"]; c = ENVIRON["C"] }
  ...'
  ```

### 2.2 同一分钟触发多个任务时随机延迟撞车
- **问题**：BusyBox `awk` 的 `srand()` 默认按秒级时间戳播种，同一秒触发的多个 cron 任务会算出完全相同的延迟秒数。
- **解决**：优先从 `/dev/urandom` 读取 2 字节无符号整数（`od -An -N2 -tu2 /dev/urandom`）；设备不支持时回退到 `$(date +%s) + $$`（混入当前进程 PID）作为种子。

### 2.3 无 `flock` 环境下的状态文件并发覆盖
- **问题**：精简版 OpenWrt 固件通常不含 `flock`，多个任务并发结束写入 `/tmp/autosign_status.txt` 时可能互相覆盖。
- **解决**：使用 POSIX 原子操作 `mkdir /tmp/autosign_status.lock` 实现轻量目录锁，并加入有限次重试与过期锁清理，兼容所有 BusyBox 环境。

### 2.4 GBK / GB18030 中文站点关键词匹配
- **问题**：部分老牌中文论坛返回 GBK/GB18030 编码，直接用 UTF-8 关键词 `grep` 会匹配失败。
- **解决**：检测到 `charset=gbk/gb2312/gb18030` 且系统存在 `iconv` 时，先转码到临时 UTF-8 文件，再同时用于日志摘要与关键词匹配。

### 2.5 BusyBox `ash` 中 `local var=$(cmd)` 会吞掉退出码 `$?`
- **问题**：在 BusyBox `ash` 里，`local script_out=$(sh "$tmp_script" 2>&1)` 之后的 `$?` 永远是 `0`（`local` 内建命令自身的退出码，而不是 `sh` 的退出码），会导致在线脚本即使 `exit 1` 也被误判为成功！
- **解决**：必须拆成两行先声明 `local`，再赋值捕获 `$?`：
  ```sh
  local script_out
  script_out=$(sh "$tmp_script" 2>&1)
  local exit_code=$?
  ```

---

## 3. LuCI 交互与功能设计经验

1. **手动测试必须跳过长间隔重试**：LuCI `fs.exec` 通过 `rpcd/ubus` 调用，存在默认超时限制。手动点击「测试」或「立即测试全部」（`force` 模式）时，应将 `RETRY_COUNT` 强制设为 `1`，避免因等待 60 秒重试间隔导致前端超时报错。
2. **推送渠道必须校验真实返回**：推送请求不能无脑 `>/dev/null 2>&1`，需捕获退出码与 HTTP 状态码（2xx/3xx 视为成功），失败时记录错误详情并返回非 0，避免「测试推送假成功」。
3. **Cron 表达式前后端双重校验**：自定义 Cron 直接写入 `/etc/crontabs/root`，必须在前端表单与 `init.d` 后端同时校验：必须是严格的 5 段 `[0-9*,/-]+`，禁止 `; | & \` $ > < " ' \` 及换行，防止写坏 crontab 或注入命令。
4. **Windows `Copy as cURL (cmd)` 解析兼容**：Chrome/Edge 在 Windows 下复制为 cURL (cmd) 会包含 `^&`、`^"`、`^%` 等 `^` 转义符，解析器需在分词前还原 `^` 转义，并兼容 `--json`、`-G/--get` 及 `PATCH/DELETE`。
5. **敏感字段遮罩与脱敏导出**：推送 Token/Secret 使用 LuCI `o.password = true`（带小眼睛切换），JSON 导出任务时默认勾选脱敏 Cookie，降低分享配置或截图时的泄露风险。

---

## 4. 真机部署与发布前自检清单

- **Dropbear SSH 传输兼容**：部分路由器未安装 `sftp-server`，通过 SSH 管道 `cat > /tmp/pkg.run` 传输安装包比 `sftp` 更可靠。
- **保护用户数据**：升级覆盖安装时，只覆盖插件自身文件，保留 `/etc/config/autosign` 以及用户可能存放在 `/usr/share/autosign/` 或 `/etc/autosign/` 下的自定义脚本。
- **发布前校验流程**：
  1. `python build_packages.py` 生成 `.run` / `.ipk` / `.apk`。
  2. 用 `node` 校验前端 JS 语法，并对 cURL 解析器与 Cron 校验跑单元测试。
  3. 用 POSIX `sh -n` 校验 `autosign.sh`、`init.d/autosign` 与 `.run` 自解压脚本，并对模板替换、多关键词/正则匹配、代理选择等核心函数跑 Shell 单测。
  4. 在目标 OpenWrt 设备上用本机 `ash` 执行 `sh -n` 复核并实际访问 LuCI 页面确认。
