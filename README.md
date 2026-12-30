# LarkMac

在 macOS 菜单栏查看飞书日历，管理「我负责的」任务。使用 SwiftUI 和 AppKit 开发，支持浅色和深色外观，不占用程序坞。

<p>
  <img src="docs/calendar.png" width="334" alt="月历与当天日程">
  <img src="docs/tasks.png" width="334" alt="我负责的任务与新建任务输入框">
</p>

截图使用模拟数据。另有[深色日历](docs/calendar-dark.png)和[深色任务](docs/tasks-dark.png)预览。

## 开始使用

1. 在 [Releases](https://github.com/Hacker-XMAO/LarkMac/releases) 下载 Apple Silicon 版，解压后将 `LarkMac.app` 放入「应用程序」并打开。需要 macOS 14 或更新版本。
2. 点击菜单栏上的日期图标，选择「登录飞书」。应用内置 [飞书官方 Lark CLI](https://github.com/larksuite/cli)，无需另装命令行工具或填写密钥。
3. 初次使用时，在飞书官方页面确认创建个人应用，再按提示授权。如果组织限制应用创建或授权，请联系管理员。关闭浏览器后可从菜单栏重新打开授权页。
4. 从 v0.1.0 升级的用户可直接进入「任务」，点击「授权飞书任务」补充权限，无需先退出登录。

鼠标移到面板顶部的「日历」或「任务」标签，停留约 0.12 秒即可切换。移开后会停留在所选页面。快速划过标签不会切换，未提交的任务标题也会保留。

发布包使用本地临时签名，未经 Apple 公证。macOS 可能阻止直接打开下载的应用。也可以按下方步骤从源码构建。

## 日历

月历以周一开始，按 Mac 本地时区显示。点击日期查看当天的日程、时间和地点，悬停可查看完整标题。三颗圆点表示三项或更多日程。支持全天、跨天和重复日程。

- 使用方向键 ← / → 翻月，按 ⌘T 回到今天。日历保持只读。
- 打开月历后会预加载前后月份，在内存中保留最多七个月的数据。翻回已加载的月份直接显示，过期数据在后台更新。
- 日历和任务每五分钟在后台同步一次。打开面板时，当前页的数据如果已超过一分钟，也会在后台更新。同步时保留现有内容，仍可操作。

## 任务

- 「我负责的」显示分配给当前用户的飞书任务，包含没有截止日期的任务，与月历选中的日期无关。
- 在「新建任务」中输入标题并按回车，或点击右侧箭头。新任务会自动分配给自己。
- 点击圆圈立即标记完成。展开「已完成」可查看最近完成的 3 项，点击蓝色勾选框可取消完成。更早的记录保留在飞书。
- 勾选后应用会在后台同步到飞书，失败时自动恢复该任务的原状态。未完成列表支持分页加载。
- 点击面板外部、按 Esc 或切换桌面可关闭面板。点击右上角的更多菜单，或右键点击菜单栏图标，可退出登录或退出应用。

## 数据与权限

- 使用 [Lark CLI v1.0.102](https://github.com/larksuite/cli/releases/tag/v1.0.102) 以用户身份读取主日历和任务。登录请求 `calendar:calendar.event:read`、`task:task:read` 和 `task:task:write`。CLI 还会申请 `offline_access` 以便续期。
- 应用只在你提交新任务或切换完成状态时写入飞书任务。不会写入日程、删除任务或给其他人分配任务。
- LarkMac 不设中转服务器，不建立日程或任务数据库。认证信息由 CLI 管理，单独使用 `~/Library/Application Support/LarkMac/CLI/` 配置目录。退出登录会清空当前日程和任务，并调用 `auth logout`，保留应用配置供下次登录。
- 本项目由社区开发，与飞书官方没有隶属关系。

## 从源码构建

安装包含 Swift 5.10 或更新版本的 Xcode，在仓库根目录执行以下命令。

```bash
swift test
./Scripts/build.sh
open dist/LarkMac.app
```

打包脚本按构建 Mac 的架构下载官方 CLI，校验固定 SHA-256 和代码签名后生成 `dist/LarkMac.app` 与 ZIP 文件。直接运行 Swift 包时没有内置 CLI，请使用打包后的应用登录。

测试使用独立的模拟 CLI，无需账号。运行 `./Scripts/preview.sh` 可重新生成界面截图。

## 许可

[MIT](LICENSE)。随应用分发的 Lark CLI 使用其原有的 [MIT 许可](https://github.com/larksuite/cli/blob/v1.0.102/LICENSE)，副本位于应用包的 `Contents/Resources/LarkCLI-LICENSE.txt`。
