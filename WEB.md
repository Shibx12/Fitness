# Fitness 网页版

在 iPhone Safari 打开 [Fitness](https://shibx12.github.io/Fitness/)，分享 → 添加到主屏幕 → 作为网页 App 打开。先从主屏幕打开一次，等页脚显示「可离线打开」。无需开发者账号。网页不能直接读 HealthKit。

## 导入

- **苹果健康**。在「健康」点头像 → 导出所有健康数据 → 存储到「我的 iPhone」。在网页选「导入」→「从文件导入」，选 ZIP。无法自动解压时，先在文件 App 点 ZIP，再选 export.xml 或导出.xml。文件含其他敏感数据，请妥善保管。读取时保持前台。仅解析训练摘要，跳过明确标记为室内的跑步、缺距离或时长的记录。没有室内标记时可能包含室内跑。
- **原版迁移**。原生 Fitness 选择跑步并导出 CSV。导入网页可保留已有心率区间、心率、分段配速、步频、分钟海拔和效率值。英里分段保留原分段位置，配速换算成分/公里。缺失值显示为横线。没有摘要时，以采样点算术平均显示心率或步频。
- **日常同步**。可选第三方 [Health Auto Export](https://help.healthyapps.dev/en/health-auto-export/export-format/workouts/)，部分功能可能收费。授权读取训练后，在「快捷指令」新建指令，选 Export Workouts，最近 7 天、Running、JSON v2，关闭路线，按需包含心率。添加「从输入中获取文本」和「拷贝到剪贴板」，设置仅本机、短时过期。运行后从主屏幕打开 Fitness → 导入 → 粘贴快捷指令数据。若输出为文件可直接选 JSON，压缩包需先解压。支持 Running、Outdoor Running、跑步、户外跑步，距离单位 m、km、mi。仅保留摘要和可识别的心率点。请核对是否包含室内跑。
- 可以尝试用 Apple Watch 体能训练结束自动化运行上述指令。手表回传延迟、锁屏授权和第三方版本可能影响结果。网页不会后台读取剪贴板，仍需手动粘贴。也可以直接手动记录。
- 同一开始秒按一次跑步处理，优先保留旧值，补充空字段。跨来源开始时间不同可能重复，可选中对应记录后在「导入 → 备份与管理」删除。周一为每周起点，日期按设备当前时区显示。

数据保存在当前网站的 IndexedDB，无账号和云端同步。Safari 和主屏幕可能不共享存储。网站托管方会收到普通页面请求。请仅使用受信任的站点，同一域名的其他网页可能共享存储。定期导出 JSON，换机或清除网站数据前请备份。CSV 摘要只用于表格分析，恢复请选 JSON。第三方导出和剪贴板由各自系统管理。

## Maintenance

Use GitHub Pages from main /docs or publish the static app files at the root of gh-pages. No build step. Change the cache version in docs/sw.js when assets change. Close all windows and reopen online to activate an update.

Run `node --test tests/web.test.mjs` with Node 22+ and `python3 -m http.server 8080 --bind 127.0.0.1 --directory docs` for localhost. Revert the web commit and redeploy to roll back. Export local backups before switching origins.
