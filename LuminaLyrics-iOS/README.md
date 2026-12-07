# LuminaLyrics iOS 版（适配爱思助手自签安装）

LuminaLyrics iOS 是一套基于原生 **SwiftUI + AVFoundation + Canvas** 开发的 iPhone / iPad 伴侣版，专为 Windows 下通过 GitHub 云端编译出 `.ipa` 并使用 **爱思助手（i4Tools）** 签名安装而设计。

## 已内置功能
- **专辑流体光影背景**：`Canvas` 30fps+ 实时提取专辑封面色彩驱动流动光斑
- **多格式逐字歌词**：支持 `.ttml`（AMLL）、`.yrc`（网易云）、`.qrc`（QQ 音乐）与增强型/普通 `.lrc`（含双语翻译与时间轴偏移微调）
- **6 种律动歌词预设**：流光溢彩、云阶律动、倾诉微倾、灵动居中、经典波浪、极简聚焦 + 粒子火花
- **真后台播放与锁屏控制**：熄屏/切后台继续播放，支持锁屏封面、进度条、耳机线控及拔线暂停、断点续播
- **爱思助手文件共享 / 文件 App 导入**：支持 MP3 / FLAC / M4A / WAV / AAC 等音频与歌词文件直接拖入，也内置了一键试听演示曲目
- **Navidrome / Subsonic 私有云曲库**：局域网/公网串流播歌、拉取封面与歌词

---

## 第一步：在 Windows 上用 GitHub Actions 云端生成 `.ipa`

由于苹果规定 `.ipa` 必须由 macOS 上的 Xcode 打包，仓库已内置自动化脚本 [build-ios-ipa.yml](../.github/workflows/build-ios-ipa.yml)，无需本地 Mac：

1. 在 GitHub 新建一个仓库（公开或私有均可，公开仓库 Actions 免费无限额度）。
2. 在本目录打开终端，把整个项目推送到你的 GitHub 仓库：
   ```powershell
   git init
   git add .
   git commit -m "Add LuminaLyrics iOS companion app"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
3. 打开 GitHub 网页仓库顶部的 **Actions** 标签页，等待 `Build iOS IPA (for i4Tools)` 运行变成绿色对勾（约 2~3 分钟）。
4. 点进该次运行记录，在页面底部的 **Artifacts** 中下载 `LuminaLyrics-iOS-IPA`，解压后得到 `LuminaLyrics-1.0.0-iOS-unsigned.ipa`。

---

## 第二步：使用爱思助手签名并安装到 iPhone

1. 手机用数据线连接电脑，打开电脑版 **爱思助手**，手机上点「信任」。
2. 顶部进入 **工具箱 → IPA 签名**。
3. 点「添加 IPA 文件」，选中下载好的 `LuminaLyrics-1.0.0-iOS-unsigned.ipa`。
4. 选择 **使用 Apple ID 签名**，添加你的个人 Apple ID（如开了双重认证按提示输入验证码；也支持直接使用已有的开发者证书）。
5. 勾选该证书后点 **开始签名**，签名成功后点击 **立即安装** 即可装到手机桌面。
6. **首次打开授权**：打开手机 `设置 → 通用 → VPN 与设备管理`，找到你的 Apple ID 开发者证书并点「信任」，之后就能正常启动使用了。

> **7 天续签提示**：普通免费个人 Apple ID 签名有效期为 7 天。到期后无需卸载，直接用爱思助手重新签名并覆盖安装即可；LuminaLyrics 的曲库记录全部采用相对路径存储，覆盖续签后本地歌曲、收藏与断点进度都会完整保留。

---

## 第三步：往 iPhone 里传歌与歌词

- **方法 A（推荐，电脑直传）**：连接爱思助手 → 我的设备 → **应用游戏** → 找到 `LuminaLyrics` → 点击右侧 **文件共享**，直接把音频文件和同名 `.lrc` / `.ttml` / `.yrc` / `.qrc` 拖进去，在 App 首页点一次「扫描文件共享」即可自动归档。
- **方法 B（手机本地导入）**：在 App 首页或曲库点 `+` 号，直接从 iOS「文件」App / iCloud / 隔空投送导入。
- **方法 C（私有云曲库）**：在「设置」里填写 Navidrome / Subsonic 服务器地址和账号即可直接在线串流。
