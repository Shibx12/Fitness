# Fitness 网页版

在 iPhone Safari 打开 [Fitness](https://fitness-shibx12.sbx414.workers.dev/)，分享 → 添加到主屏幕 → 作为网页 App 打开。先从主屏幕打开一次，等页脚显示「可离线打开」。无需开发者账号。网页不能直接读 HealthKit。

## iPhone 一键导入

1. 安装 Sindre Sorhus 的免费 [Actions](https://apps.apple.com/app/id1586435171)，打开一次。如果快捷指令仍提示找不到操作，重启 iPhone 后重试。然后在「文件」中点开个人的「Fitness 跑步同步.shortcut」，选择添加快捷指令。不要把个人指令上传到公开仓库。
2. 解锁手机，等 Apple Watch 的记录出现在「健身」中，再运行指令。首次请允许 Actions 读取体能训练和相关指标，允许在默认浏览器中打开 Fitness，核对网页显示的时间、距离和次数后确认配对。网页只在配对后才写入数据。在「管理 → 如何用手机免费同步？」可解除配对。
3. 指令从最近 12 次训练中选取跑步，可能含室内跑。仅导入开始时间、时长、距离和可用的平均心率。没有路线、逐点曲线或心率区间。需要更多历史时仍可导入文件。重复运行按开始秒去重。
4. 在「快捷指令」里将此指令添加到主屏幕，之后点这个图标导入。系统仍可能要求授权。若浏览器已缓存旧网页，关闭该网站所有窗口后联网重开，再运行一次。
5. 浏览器和原先的主屏幕网页可能使用不同的存储。如需自动云同步，在指令打开的浏览器中设置一次「管理 → 加密云同步 → 记住密钥」。另一端用同一密钥手动同步。无需把密钥写入指令。

摘要以 Base64 编码放在网址 # 后，网页读取后立即移除。该片段不随 HTTP 请求传输，但并未加密，浏览器历史和同步记录可能保留。不要分享网址、运行截图或指令文件。配对标识用于识别曾授权的指令，不是云端凭证。仅对自己刚刚发起的导入确认配对。

## 心率区间

选择跑步后，点击「心率区间 → 本次」。快捷指令只提供平均心率，无法据此还原区间时长。可导入带区间的原生版 CSV，或按苹果「健身」心率详情补录五段时长。百分比按有记录的区间总时长计算。手动补录仅保存在当前浏览器，不进入云同步或导出备份。删除该次跑步或清除浏览器数据也会删除补录值。已有导入区间优先显示。

## 导入

- **苹果健康**。在「健康」点头像 → 导出所有健康数据 → 存储到「我的 iPhone」。在网页点「导入健康包」，选 ZIP。无法自动解压时，先在文件 App 点 ZIP，再选 export.xml 或导出.xml。文件含其他敏感数据，请妥善保管。读取时保持前台。先读取室内和户外跑步，再读取跑步时段内的心率，按 10 秒取平均绘图。缺少有效距离或时长的记录会跳过。可重新导入最新健康包补齐缺失的曲线，保留同一开始秒的已有值。已记住密钥时曲线也会加密同步。心率曲线不等于手表的心率区间。
- **原版迁移**。原生 Fitness 选择跑步并导出 CSV。导入网页可保留已有心率区间、心率、分段配速、步频、分钟海拔和效率值。英里分段保留原分段位置，配速换算成分/公里。缺失值显示为横线。没有摘要时，以采样点算术平均显示心率或步频。
- **已有第三方导出工具时**。可选第三方 [Health Auto Export](https://help.healthyapps.dev/en/health-auto-export/export-format/workouts/)，部分功能可能收费。授权读取训练后，在「快捷指令」新建指令，选 Export Workouts，最近 7 天、Running、JSON v2，关闭路线，按需包含心率。添加「从输入中获取文本」和「拷贝到剪贴板」，设置仅本机、短时过期。运行后从主屏幕打开 Fitness → 管理 → 其他导入方式 → 粘贴快捷指令数据。若输出为文件可直接选 JSON，压缩包需先解压。支持 Running、Outdoor Running、跑步、户外跑步，距离单位 m、km、mi。仅保留摘要和可识别的心率点。请核对是否包含室内跑。
- 可以尝试用 Apple Watch 体能训练结束自动化运行上述指令。手表回传延迟、锁屏授权和第三方版本可能影响结果。网页不会后台读取剪贴板，仍需手动粘贴。也可以直接手动记录。
- 同一开始秒按一次跑步处理，优先保留旧值，补充空字段。跨来源开始时间不同可能重复，可选中对应记录后在「管理 → 备份与管理」删除。周一为每周起点，日期按设备当前时区显示。

## 免费云同步

1. 从主屏幕打开网站，选「管理 → 加密云同步」，填入站点所有者的专属 43 位同步密钥，点「立即加密同步」。其他设备用同一密钥手动同步即可取回记录。访客可本地使用，不能创建云账户。
2. 仅在自己的设备上勾选「记住密钥」，会在本机 localStorage 保存密钥，并在以后导入和手动新增后尝试同步。网页不会在后台访问 Apple 健康。没有勾选时每次需手动同步。若失败，请联网后重试。
3. 设备先从 Cloudflare D1 读取加密备份，解密后合并，按开始秒去重，双方已有字段各自优先。设备端用 Web Crypto HKDF 分离访问凭证和加密密钥，压缩后用 AES-GCM 加密。每份密文上限 1.8 MB。服务端能看到请求时间和密文大小，收不到原始健康包、解密密钥或 GPS。持有同步密钥的人能读写和清空云端副本，请保管在密码管理器里，不要提交仓库。
4. 删除只影响本机，下次同步会合并回来。要重建云备份，请先备份 JSON，关闭其他设备自动同步，清空云端副本，确认本机记录正确后再同步。旧设备的记录也需相应处理。Cloudflare 的数据库恢复机制可能短期保留历史版本。
5. 在 Workers Free 下超额会暂停服务，不会通过此应用自动升级。未配置付费第三方服务。可查阅 [D1 免费额度](https://developers.cloudflare.com/d1/platform/pricing/)。

Safari、主屏幕 App 和旧域名可能各自使用独立存储。定期在「管理 → 备份与管理」导出 JSON，换机前保存密钥和备份。JSON 是明文，请妥善保管。恢复时用「导入健康包」选择 JSON。CSV 摘要仅供分析。

## Maintenance

Cloudflare Workers serves docs/ plus cloud/worker.mjs. GitHub hosts source only. Bump the cache version in docs/sw.js when changing assets. Close all windows and reopen online to activate an update.

Run `node --test tests/*.mjs` with Node 22+ and `python3 -m http.server 8080 --bind 127.0.0.1 --directory docs` for local UI checks without cloud access. Deploy with `wrangler deploy --config cloud/wrangler.jsonc` preserving the existing SYNC_VERIFIER secret. For a separate installation use a new D1 database, update the config and apply cloud/schema.sql. Generate 32 random bytes as unpadded base64url offline and keep outside the repository. Run `node cloud/provision.mjs /private/path/to/key` to generate verifier JSON for Wrangler's --secrets-file. Never upload the key. Changing the key requires exporting records and restoring them with a fresh vault. Use Workers version rollback for code changes. Export local backups before switching origins.
