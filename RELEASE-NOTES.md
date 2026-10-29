# WorkBuddy 手机签到技能 v1.3.0 发布说明

> 发布日期：2026-10-23 ｜ 适用：手机端 WorkBuddy（移动优先）｜ 基线版本：v1.2.0

## 一、本版本要解决的真正问题

v1.2.0 已经能做"短信登录 + 被动续期 + 三处配置"，日常能跑。但把它放到
"长期全自动"的尺度上看，有三个会在第 30~60 天集中爆发的问题：

1. **链条半年不走一次**。v1.2.0 的 refresh 只在 access_token 401 时才触发，
   意味着 refresh_token 链条平均 60 天才被走一遍。链条真的断了（被踢下线、
   接口变更、domain 变更），可能要过一个多月才在某个 401 里暴露，
   而那时连签已经断了，积分已经丢了。
2. **refresh 请求不稳定**。v1.2.0 的 checkin.py 轮换请求**没带 X-Domain**
   （sms-login.py 带了，两个脚本行为不一致），个别账号/域名下直接失败。
3. **PC 登录态里的 refresh_token 会被静默丢掉**。v1.2.0 的 setup.py 定义了
   `RT_KEYS`，但 `deep_extract` 从未匹配它——从登录态文件/JSON 注入时，
   access_token 进配置了，refresh_token 没了，自动续期从起点就断。

外加一个结构性问题：四个脚本各自复制了一份 `CONFIG_PATHS` 和一套读写逻辑，
v1.2.0 经验教训 #4 反复强调"路径必须一致"——靠人记，不如靠代码保证。

**v1.3.0 的思路：把"被动续期"改成"主动轮换"，把重复代码收敛成唯一真相源。**

## 二、v1.3.0 变更清单

| 文件 | 变更 |
|------|------|
| `scripts/wbcommon.py` | **新增**。共享模块：三处配置路径唯一真相源；原子写入 + 字段合并 + 0600 + 旧 refresh_token 自动转存 `refresh_token_prev`；双令牌轮换 `rotate_tokens()`（X-Domain 兜底 + 旧令牌备份重试 + rotated_at 记录）；脱敏 / JWT 解析 / 递归提取 / 过期归一化 |
| `scripts/checkin.py` | **核心升级**。新增 `--refresh-policy always/auto/never`，默认 **always**：每次运行先主动轮换再签到；轮换请求带 X-Domain 且失败自动切备用域；RESULT 行新增 `rotated=yes/no`；401/403 被动兜底保留 |
| `scripts/sms-login.py` | 重构到 wbcommon；`verify` 成功记录 `rotated_at`（链条起点）；`refresh` 复用 `rotate_tokens`，获得双 domain + 旧令牌备份能力；`status` 展示上次轮换时间 |
| `scripts/setup.py` | **修复 RT 丢失 bug**：`deep_extract` 补上 `refresh_token` / `refresh_token_prev` / `rotated_at` 提取；候选路径补 Windows `%LOCALAPPDATA%`；写入走 wbcommon |
| `scripts/doctor.py` | 新增「轮换新鲜度」检查（rotated_at 超 3 天未更新 → 告警，说明调度没跑或轮换一直失败）和「旧令牌备份」检查；必需脚本清单加 wbcommon.py；结论分支补"仅有 RT 可恢复" |
| `scripts/daily-checkin.sh` | 失败后置 doctor.py 根因诊断（汇报直接带病因） |
| `scripts/skill_guard.py` | **新增**。全盘扫描所有签到技能副本（多目录/多命名），按文件指纹判定能力，标出「旧版·仅PC令牌」，输出版本表与可执行清理命令；解决"PC 装过旧版 + 手机装新版 → 手机端被读到旧逻辑签不了到" |
| `scripts/doctor.py`（续） | 新增「旧版副本」检查项（调用 skill_guard.scan），旧版残留直接标红 |
| `USAGE.md`（原 `使用说明.md`） | **新增**。面向用户：多副本冲突三层根因、30 秒体检、四步修复（清场→装一份→**新开对话**→验身份）、症状对照表、三条铁律 |
| `SKILL.md`（续） | 新增「第 0.5 步：确认自己不是旧版」；经验教训 #13（多副本冲突是"装不上"头号原因）#14（旧版要能被识别而非仅被覆盖） |
| `SKILL.md` | version 1.3.0；新增「轮换策略」章节；决策树补 rotated=no 分支；经验教训 #11（链式令牌必须主动轮换）#12（定义了就要用——祭天台 RT_KEYS 死代码）；凭证字段表补新字段 |
| `_meta.json` | version 1.2.0 → 1.3.0 |

## 三、从 v1.2.0 升级（config.json 完全兼容）

```bash
# 1) 解包覆盖（保持目录名）
unzip workbuddy-mobile-checkin-v1.3.0.zip -d ~/.codebuddy/skills/

# 2) 自检
python3 ~/.codebuddy/skills/workbuddy-mobile-checkin/scripts/doctor.py

# 3) 跑一次（自动补齐新字段：rotated_at、refresh_token_prev）
python3 ~/.codebuddy/skills/workbuddy-mobile-checkin/scripts/checkin.py --no-notify
```

旧 config.json 无需手工改：首次轮换成功后 `rotated_at` / `refresh_token_prev`
自动写入；升级后第一次 doctor 提示"从未轮换"属正常，跑一次 checkin.py 即消。

## 四、定时任务（与 v1.2.0 相同的指令，行为更强）

```
S=/root/.codebuddy/checkin/daily-checkin.sh; if [ -f "$S" ]; then bash "$S"; else bash /root/.codebuddy/skills/workbuddy-mobile-checkin/scripts/daily-checkin.sh; fi
```

每天一次的执行时序：**轮换令牌 → 回写三处配置 → 查状态 → 签到/跳过 → 汇报**。
任何一步失败都有明确退出码；调度方只需认 0/1/2。

## 五、发布前自验记录（2026-10-23，本机实测）

| 验证项 | 方法 | 结果 |
|---|---|---|
| 语法 | `python3 -m py_compile` 全部 6 个脚本 | ✅ 通过 |
| 分发态自检 | 无 config 环境跑 doctor.py | ✅ 正确输出"凭证未注入（分发态）"，退出码 1 |
| **多副本冲突检测** | 在存在 v1.0.0 旧副本的真实环境跑 skill_guard.py | ✅ **真实复现用户故障**：正确识别 `/root/.codebuddy/skills/workbuddy-mobile-checkin` 为「旧版·仅PC令牌 @1.0.0」，输出版本表 + 清理命令，退出码 1；doctor 同步标红「旧版副本」 |
| 轮换失败路径 | 伪造 refresh_token 实跑 checkin.py | ✅ 打满 域名×令牌 全部组合后以 `RESULT=CREDENTIALS_INVALID` + 退出码 2 退出（真实接口返回 401，非模拟） |
| 配置写入 | 单元级验证 write_configs 合并/备份/原子写 | ✅ 旧 RT 正确转存 refresh_token_prev |
| 泄漏自检 | 全包 grep `eyJ` / config.json / 日志文件 | ✅ 无明文令牌、无凭证文件、无 `__pycache__` |

## 六、上传到技能仓库

打包产物：`workbuddy-mobile-checkin-v1.3.0.zip`（已通过泄漏自检）

1. 浏览器打开 **https://www.skillhub.cn/publish**（需登录技能作者账号）
2. 选择「更新已有技能」，slug 填 `workbuddy-mobile-checkin`
3. 上传 zip，版本号确认 `1.3.0`，发布
4. 发布后在技能详情页确认文件列表：`scripts/` 下应有 **7 个文件**
   （wbcommon.py / checkin.py / sms-login.py / setup.py / doctor.py / skill_guard.py / daily-checkin.sh），
   缺 wbcommon.py 或 skill_guard.py 说明传错了包。

> 自动化会话内上传会被沙箱策略拦截（auth.proxy 对上传路径返回 403），上传动作需本人在浏览器完成。

## 七、已知权衡（不阻断发布，写在这里备查）

- **always 策略多一次 HTTP 请求/天**：可忽略，换来 24 小时故障发现半径。
- **轮换成功后若三处配置全部写坏**（磁盘满等极端情况）：下次运行会用配置里旧的
  refresh_token——若服务端是单次有效设计，会失败并回退 `refresh_token_prev`，
  仍失败则退出码 2 引导重登。三处同时写坏概率极低，且最坏结局与 v1.2.0 相同
  （重登），不会更差。
- **X-Domain 双域名兜底**是经验值，非官方文档；个别账号两个域都拒时以退出码 2
  暴露，不静默。
