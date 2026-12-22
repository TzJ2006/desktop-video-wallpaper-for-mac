# 壁纸订阅协议 v1 · Wallpaper subscriptions

## 创建订阅

1. 复制[示例索引](subscription.example.json)，替换示例网址、作者、授权和素材。示例域名仅用于说明。
2. 把索引和有权提供的素材发布到 HTTPS 静态站点，使用无需登录且不重定向的直链。不要把密钥写进链接，应用会在本地保存索引及其网址。
3. 在「探索 → 订阅」粘贴索引完整地址。以斜杠结尾的目录地址会自动追加 `manifest.json`。
4. 按名称、作者、类型或标签搜索，选好画质后点「加入壁纸库」。视频和图片下载后才入库。网页仅保存链接，应用网页壁纸后才会访问网站。

## Publishing a feed

Copy the [example](subscription.example.json) and replace all sample URLs, media, credits and rights information. Host the JSON and authorized media on HTTPS using direct URLs without authentication or redirects. URLs are stored on disk, so keep credentials out of them. Paste the feed URL in Discover → Subscriptions. A trailing slash selects `manifest.json` in that directory.

Search locally by title, author, type or tag. Add to Library downloads images and videos or saves a web link. Applying a web link loads the remote site. Refresh is manual. An unsuccessful refresh leaves the last valid catalog intact.

## JSON

| 字段 / Field | 规则 / Rules |
| --- | --- |
| `version`, `name`, `wallpapers` | 必填 / Required. Integer 1, nonempty name, array of up to 2,000 items. |
| `more`, `license` | 可选 / Optional HTTPS links to source and license pages. |
| `id`, `title`, `type`, `url` | 必填 / Required per item. Unique string ID, title, media type and HTTPS URL. Relative links resolve against the index. |
| `type` | `video` (.mp4, .mov, .m4v), `image` (.jpg, .jpeg, .png, .gif), `web` (HTTPS page). |
| `author`, `tags`, `category`, `resolution` | 可选 / Optional author, search terms, category and resolution label. |
| `thumbnail`, `variants`, `mirrors`, `sha256` | 可选 / Optional HTTPS thumbnail, multi-quality `variants` array, fallback mirror URLs and lowercase 64-char SHA-256 checksum. |
| `source`, `license`, `licenseURL` | 可选 / Optional original page URL, license name and license URL. Item links override source defaults. |

索引每份最大 2 MiB，视频 1 GiB，图片 40 MiB。最多允许 3 次同为 HTTPS 的安全重定向，禁止 HTTP 降级。支持断点续传、镜像回退与可选 SHA-256 校验。无效条目会被跳过，重复 ID 仅保留第一条有效记录。替换媒体内容时请使用新网址，同一网址会复用已有下载。可在「探索 → 存储」或通用设置中安全清理未被引用的托管下载文件。

Limits are 2 MiB per index, 1 GiB per video and 40 MiB per image. Up to 3 HTTPS-only redirects are permitted (HTTP downgrades are rejected). Resumable transfers, mirror fallback and optional SHA-256 verification are supported. Unsupported items are skipped; the first valid entry for each ID wins. Manage and safely purge unreferenced managed downloads from Discover or General Settings.

## Curated Catalog & Community Packages

内置精选目录离线快照见 [curated-catalog.json](curated-catalog.json)（收录 ESO CC BY 4.0 天文延时 1080p/4K 视频，不主动联网）。

社区 Lively `.zip` / `.lively` 或本地 HTML5/WebGL 文件夹可在「探索 → 壁纸包」导入，自动拦截 Zip-Slip、符号链接、可执行文件与外部网络请求；如包内包含内联 `<script>`，默认禁用，用户可按包显式开启（仍禁止联网）。

See [curated-catalog.json](curated-catalog.json) for the bundled offline snapshot of CC BY 4.0 ESO astronomy time-lapses (zero background requests). Community Lively `.zip`/`.lively` archives and local HTML5/WebGL folders can be imported under Discover → Packages with Zip-Slip, symlink, executable and network isolation protections. Inline `<script>` tags are blocked by default and may be enabled per package with explicit user confirmation (external networking remains blocked).

## Aerial

也可以提交 [Aerial 在线源](https://github.com/AerialScreensaver/AerialCommunity/blob/master/CreatingASource.md)的 `manifest.json`。应用通过 `manifestUrl` 获取条目。添加前请确认视频使用许可。

Aerial online manifests use `name` and `manifestUrl`. Local sources are excluded. The entry document may be an array or a dictionary containing `assets` or `entries`. Supported quality keys, in preference order, are `url-1080-H264`, `url-1080-SDR`, `url-1080-HDR`, `url-4K-SDR`, `url-4K-HDR`. Review individual source terms before downloading.

## HTML

订阅中的 `web` 项指向在线网页。内置离线包使用严格 CSP，脚本需要单独提供为 .js 或 .mjs 文件。此版本不从订阅安装 ZIP 包。

Web entries reference remote pages. Bundled offline scenes use a strict content security policy and require external script files within the package. Subscriptions cannot install ZIP packages.
