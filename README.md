# LarkMac

在 Mac 菜单栏点一下日期，查看飞书主日历。用 SwiftUI 和 AppKit 编写，跟随系统浅色与深色外观，不占用程序坞。

<p>
  <img src="docs/calendar.png" width="334" alt="浅色月历，选中 12 月 16 日，下方列出三项日程">
  <img src="docs/calendar-dark.png" width="334" alt="深色模式下的月历和日程">
</p>

截图使用模拟日程。当前版本只读，不会创建、修改或删除日程，也不包含待办。

## 开始使用

1. 在 [Releases](https://github.com/Hacker-XMAO/LarkMac/releases) 下载 Apple Silicon 版，解压后将 `LarkMac.app` 放入「应用程序」并打开。需要 macOS 14 或更新版本。
2. 点击菜单栏上的日期图标，选择「登录飞书」。应用内置 [飞书官方 Lark CLI](https://github.com/larksuite/cli)，无需另装命令行工具或填写密钥。
3. 首次使用时，在飞书官方页面确认创建个人应用，随后按提示授权读取日程。若组织限制创建应用或授权，请联系管理员。页面关闭后，可从菜单栏重新打开授权页。
4. 完成后再次点开菜单栏日期。点击任意一天查看安排，点击「今天」回到当天。圆点表示日程数量，三颗表示三项或更多。悬停可查看完整标题和地点。

发布包使用本地临时签名，未经 Apple 公证。macOS 可能阻止直接打开下载的应用。如有顾虑，可以按下方步骤自行从源码构建。

## 常用操作

| 操作 | 方式 |
| --- | --- |
| 切换月份 | 点击左右箭头，或使用方向键 ← / → |
| 回到今天 | ⌘T |
| 手动刷新 | 点击刷新按钮或按 ⌘R |
| 退出登录或退出应用 | 点开日程区的更多菜单，或右键点击菜单栏日期图标 |

月历以周一开始，按 Mac 本地时区显示。支持全天日程、跨天日程和重复日程实例。打开面板时会刷新超过一分钟的数据，面板持续打开时约每五分钟刷新一次。

## 数据和权限

- 使用 [Lark CLI v1.0.102](https://github.com/larksuite/cli/releases/tag/v1.0.102) 的 `calendar +agenda --as user` 查询月历可见范围。登录时只指定 `calendar:calendar.event:read` 日程权限。官方 CLI 还会申请 `offline_access` 以便续期。
- LarkMac 不设中转服务器，不建立日程数据库。认证信息由 CLI 管理，单独使用 `~/Library/Application Support/LarkMac/CLI/` 配置目录。退出登录会调用 `auth logout` 并清空当前日程，保留应用配置以供下次登录。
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
