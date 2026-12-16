# Threader Web Demo

给俱乐部教练组和分析师看的演示站：用 2026 赛季中超、中甲、中乙的 Opta 事件数据，加上焦点球队的全场比赛视频，展示 Threader 的比赛与战术分析。部署在 `threader.matchmate.chat`，启用 PIN 后可只读访问，不让搜索引擎收录。

术语见 [GLOSSARY.md](GLOSSARY.md)，难以回头的决定见 [docs/adr/](docs/adr/)。

## 范围

| 项         | 决定                                                                           |
| ---------- | ------------------------------------------------------------------------------ |
| 受众       | 俱乐部教练组与分析师（销售演示）                                               |
| 数据       | 2026 赛季中超 240 场、中甲 240 场、中乙 359 场，来自 `opta-scraper` 的数据湖 |
| 焦点球队   | 宁波队（中甲）、厦门飞鹭（中乙），各 30 场，都有整季全场视频可用               |
| 视频       | 先上一支焦点球队的整季全场；视频与数据合计不超过 60 GB                         |
| 访问       | 四位共享 PIN 验证、只读，不让搜索引擎收录                                       |
| 设备与语言 | 电脑浏览器；界面、队名、人名全部中文                                           |
| 问答       | DeepSeek，与 threader-desktop 用同一个 API                                     |

## 不做

- 手机布局、多语言（[ADR 0005](docs/adr/0005-desktop-browser-chinese-only.md)）
- 账号、收藏、批注等由访问者写入的内容（[ADR 0002](docs/adr/0002-public-read-only.md)）
- 原始数据下载或批量查询接口（同上）
- 2024、2025 赛季
- xG 等自建模型指标（暂不做）
- 复用 threader-desktop 的 `@threader/core` 或 CDF（[ADR 0001](docs/adr/0001-opta-native-data-layer.md)）

## 数据

- 读 `opta-scraper` 数据湖里的 parquet（事件）和 `squads/*.json`（名单、球衣颜色、简称，以及球员页页头的出生日期、身高、体重、惯用脚、国籍、加盟时间）。原始 feed JSON 只在 parquet 缺字段时回查，例如补时公告、当地开球时间。
- 覆盖级别：中超 15，中甲、中乙 13（各有 2 场为 12）。两支焦点球队的 60 场全是 13。
- 跨联赛对比只用三个联赛都有的字段。中超独有的细节（过人类型、传中类型、抢断与拦截的触球方式、身体姿态）不进跨联赛排名；抢断尝试、过人、争顶这类计数，中超的记录口径也明显更细。
- Opta 只有英文和拼音名，中文名要另找来源。实际出场的球员：中超 438 人、中甲 474 人、中乙 725 人。来源是网易彩票：`pipeline/threader_demo/names.py` 逐场按「主客 + 球衣号」把网易的首发和替补对到 Opta 的出场名单，多场投票；网易只保留 9 月以后比赛的出场名单，之前就离队或没再出场的球员改用球队阵容页（同号码 + 拼音核对）。结果在 `data/names/`：上过场的 1,562 人里 1,511 人有中文名（96.7%），厦门飞鹭 32/32、宁波队 32/33；`review.csv` 列出没对上（51 人上过场）、只靠号码对上（22 人）和名字不一致（3 人）的球员，等人核对。队名取自网易赛程里的简称（如「宁波队」「辽宁铁人」），不带赞助商。
- 中乙保级组 10/31 赣州瑞狮 vs 泰安天贶没有踢：赣州瑞狮主场不具备办赛条件，判弃权 0–3。Opta 没有这场的事件；结果记在 `data/awarded-results.csv`，只计入积分榜。
- 数据湖的合规约定照样适用：只发布分析结果和图，不发布原始数据；标注数据来源；不暗示与 Opta / Stats Perform 有合作。球员资料只发布算好的年龄，不发布出生日期。

## 视频

- 源文件是直播吧的直播录像（左上角有水印，画面里没有比赛计时）：1080p H.264 + AAC 立体声，文件头已在前面。有两种来源，30 fps 的关键帧间隔最长 8.3 秒，25 fps 的固定 2 秒。
- 去掉赛前、中场休息和赛后之后约 95–100 分钟，源文件约 2.5 GB/场，一队 30 场约 75 GB，必须转码后再上。
- 规格：720p（源文件码率低，1080p 并不比 720p 多保留细节）、视频约 2 Mbps、关键帧固定 2 秒、AAC 96 kbps，约 1.6 GB/场、30 场约 48 GB；空间紧时用 1.5 Mbps，30 场约 37 GB。在这台 Mac 上用 x264 slow 约 5 倍速，一场约 20 分钟。
- 每场四个对时点：上下半场各自开始和结束在视频里的位置，记在 `data/video-sync.json`。事件按所在半场的两个对时点线性换算到画面上，因为直播录像每个半场会丢几秒（9/19 那场上半场约 4 秒、下半场约 6 秒），画面上的计时也不可靠。
- 对时点对的是 Opta 的半场开始、结束事件：开始是开球时球被踢出那一帧；Opta 的结束事件常比终场哨晚几秒到二十来秒（6/13–8/05 山西队四场里最多晚约 18 秒），所以结束点按「Opta 里最后一个能在画面上认出的动作（门将出球、拿球等）+ 它到结束事件的秒数」来定，再用画面计分牌的计时查这个半场有没有丢画面、用进球复核。山西队那三场 25 fps 的录像都在第 91 分钟左右丢了 2–3 秒画面。
- 剪辑按对时点用脚本做。

## 服务器

`threader.matchmate.chat` 和主站是同一台腾讯云机器（Ubuntu 24.04、nginx 1.24，`ssh tencent-dev`）。出口带宽约 12–20 Mbps，同时观看的只有 1–2 人。

| 服务器上的位置                      | 放什么                                                                                                                                |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `~/threader-web-demo`             | 项目 clone；`web/dist` 由 Mac 传上来，`site-data/` 在服务器上生成                                                                 |
| `~/data/opta`                     | 数据湖，结构同 opta-scraper；只放 2026 中超、中甲、中乙（约 720 MB）                                                                  |
| `~/videos`                        | 发布用的比赛视频，目录和文件名跟数据湖的 events 一样，如 `chinese-football-league-2-2026/20260919_Xiamen_Feilu_3_0_Beijing_BIT.mp4` |
| `/var/www/threader.matchmate.chat/public` | nginx 直接对外的目录（服务器管理员配好，证书是 `*.matchmate.chat` 通配证书）；由 `deploy/build-data.sh` 发布，不要手动改 |

第一次部署和以后每次更新都是两步：

1. Mac 上 `deploy/push-from-mac.sh`：构建网页并传上去，同时传视频和数据湖。服务器没有 npm，从服务器访问 GitHub 和 pypi.org 也很慢，所以网页在 Mac 上构建。只传视频用 `--videos-only`，只传数据湖用 `--data-only`；断线会自动重连接着传。
2. 服务器上 `~/threader-web-demo/deploy/build-data.sh`：用腾讯云 PyPI 镜像生成每场的数据，再把网页、数据、视频发布到 `/var/www/threader.matchmate.chat/public`，最后检查线上网站。视频用硬链接放进去，不多占硬盘；数据湖不进这个目录。整个过程不需要 sudo。

代码变了先在服务器上 `git pull`。

首次启用 PIN 时，服务器管理员运行 `sudo bash ~/threader-web-demo/deploy/install-pin.sh`，按提示输入指定的四位 PIN。脚本检查配置后重新加载 nginx。PIN 和随机会话凭证保存在服务器的 `/etc/nginx/threader-pin/credentials.conf`。数据和网页的日常发布仍按上述两步进行。发布后默认检查匿名访问是否被拦截，设置 `THREADER_PIN` 可同时检查验证后的访问和视频跳播。

## 视觉

配色、字体和球场图的画法按 Threader 设计系统：[https://claude.ai/artifact/4p5idvHEVoDDwvCmDWL2VL](https://claude.ai/artifact/4p5idvHEVoDDwvCmDWL2VL)

## 运行

站点：`/` 是问答（后端还没接，先用 4 个示例回答，页面上标明是示例）；`/teams/` 是三个联赛分阶段的积分榜；`/team/<id>/` 是每支队的整个赛季，以雷达为主：五章各一个角，点开一章是这一章自己的雷达和全部小节，另有赛程、阵容，见 [docs/team.md](docs/team.md)；`/match/<id>/` 是比赛分析，839 场都有，目前 9/19 厦门飞鹭对北京理工，以及山西崇德荣海 6/13、6/28、7/19、8/05 四场有视频，其余场次页面上写明没有视频。`/players/` 是球员入口：一个联赛、一个位置组的象限图和排名表；`/player/<id>/` 是每名上过场的球员的整个赛季（1,557 人），同样以雷达为主：这个位置最看重的五项，点开一项是它自己的雷达和场上分布、逐场、视频，六章的完整数据在「全部数据」，口径见 [docs/players.md](docs/players.md)。`/review/` 先留入口。

```bash
cd web && pnpm install
pnpm data          # 从数据湖生成 site-data/：三个联赛 839 场全部过一遍比赛分析，顺带按球员拆开，约 1 分钟
pnpm dev           # http://127.0.0.1:5180/ ，/data/ 和 /media/ 由 Vite 直接读 site-data/、media/
cd ../pipeline && uv run pytest   # 9/19 的全部读数和存好的结果一致；中乙积分榜和公布的一致；球员读数加起来等于球队读数
```

- 数据：`pipeline/threader_demo/match_analysis/`，每章一个模块，口径见 [docs/match-analysis.md](docs/match-analysis.md)。`season.py` 把每场的读数按球队加成赛季读数（整季、主场、客场、最近 5 场），并按各联赛的赛制算积分榜：中乙预赛分北区、南区，决赛阶段分冲甲组、保级A组、保级B组，预赛积分带入；同分先比相互间比赛的积分、净胜球、进球，再比全部比赛的净胜球、进球。`players.py` 把每场的读数按做动作的球员拆开，按阵型位置算出每个人在每个位置的分钟，再加上阵容文件里的资料，写出球员页的数据（`site-data/players/`）和球队页的阵容，口径见 [docs/players.md](docs/players.md)。`ask_examples.py` 生成首页的示例回答。`site.py` 给每场比赛写比赛页；焦点球队（现在是厦门飞鹭）的比赛页默认从它的角度打开，首页示例回答也围绕它。跑完会写 `data/names/missing-on-site.csv`，列出站上显示、但还没有中文名的球员（页面上先用 Opta 的名字）。
- 视频：`uv run python -m threader_demo.video_publish <match_id>` 按 `data/video-sync.json` 的四个对时点剪掉赛前、中场和赛后，转成 720p、约 2 Mbps、2 秒关键帧，写到 `media/<联赛>/<同 events 文件名>.mp4`。源视频是 `video-sync.json` 里的 `file`，相对 `THREADER_VIDEO_ROOT`（默认 `~/Dev/threader-test`）。发布文件里的对时点由剪辑位置算出，不另存。只有这个文件存在，那场比赛才算有视频。
- 访问：正式站点由 nginx 验证 PIN，保护页面、静态资源、数据和视频。验证后浏览器会保留当前会话，直接打开的子页面也会在验证后继续加载。每个页面地址（`teams/`、`team/<id>/`、`match/<id>/` 等，清单在 `site-data/pages.txt`）下放一份页面，所以链接不需要 nginx 改写。
- 本机试发布：`deploy/local-test.sh`（要 Docker）发布到 `.publish-local/`，用 nginx 1.24 在 http://localhost:8088 提供静态页面。
- 字体：拉丁字体随站点发布（`@fontsource`），中文用系统字体；Google Fonts 在大陆打不开。

## 待定

- 问答后端：要服务器管理员把 `/api` 转到我们的端口。
- 复盘：同一份内容两种看法（自己往下读、全屏一段一段讲），具体内容还没定。
