# Scanner App

一款本地优先的 Flutter 文档扫描应用。项目覆盖从图片采集、文档边缘检测、透视矫正、扫描增强和 OCR，到多页管理、隐私遮挡与 PDF 导出的完整移动端工作流。

> 当前以 Android 为主要运行平台；Web 保留 Mock/兼容实现。项目用于展示移动端工程架构、端侧图像处理、本地数据管理和复杂业务链路整合能力。

## 核心能力

- 相机拍照与相册导入
- 自动文档边缘检测与安全外扩
- 手动四角调整和透视矫正
- 彩色扫描、增强、黑白、灰度与原图滤镜
- 阴影抬亮、白纸增强、黑字增强和印章/签字颜色保护
- Android Google ML Kit 中英文 OCR
- 多页添加、删除、排序和页面级 OCR 隔离
- 标题与 OCR 全文搜索、匹配摘要和页面跳转
- 高清、标准、压缩三级 PDF 导出
- OCR 文本复制、全文分享和系统文件分享
- 文档重命名、收藏与排序
- 文字水印、像素马赛克和不透明黑色隐私遮挡
- SQLite 本地持久化，无账号、无云端依赖

## 产品流程

```mermaid
flowchart LR
    A["拍照 / 选图"] --> B["自动边缘检测"]
    B --> C["手动四角确认"]
    C --> D["透视矫正"]
    D --> E["扫描增强"]
    E --> F["OCR 识别"]
    F --> G["多页管理"]
    G --> H["水印 / 隐私遮挡"]
    H --> I["PDF 导出与分享"]
```

## 技术亮点

### 端侧扫描成像

图像处理链路完全在本地运行。边缘检测结合 Otsu、亮区分析、Sobel 辅助和多候选评分；透视矫正后继续执行白场估计、局部亮度均衡、选择性锐化和低饱和彩色保护。针对真实扫描中出现的蓝灰边缘色块，增加了边界保护与纸张质量分析。

### 可替换的服务边界

OCR、PDF、滤镜、边缘检测和透视矫正均通过服务抽象隔离。Android 使用 ML Kit OCR，Web 使用 Mock 实现；数据层通过同一 Repository 接口切换 SQLite 与内存实现，方便测试和平台兼容。

### 本地优先数据设计

文档、页面、OCR、导出记录和页面编辑操作保存在 SQLite；图片与 PDF 保存在本地文件系统。多页 OCR、搜索结果和隐私编辑均以 `pageId` 隔离，避免页面之间相互覆盖。

### 一致的隐私编辑输出

像素马赛克和黑色遮挡不会覆盖原扫描图片。编辑页预览与 PDF 导出复用同一图像渲染服务，减少位置、尺寸和效果不一致。旧版遮挡数据继续按不透明黑色显示。

## 架构

```mermaid
flowchart TB
    UI["Presentation\nFlutter pages & widgets"]
    DOMAIN["Domain\nModels, repository & service contracts"]
    INFRA["Infrastructure\nSQLite, ML Kit, image, PDF, file system"]
    DATA[("Local SQLite")]
    FILES[("Local images & PDFs")]

    UI --> DOMAIN
    DOMAIN --> INFRA
    INFRA --> DATA
    INFRA --> FILES
```

主要功能按 `features` 分层：

```text
lib/
├─ app/                 路由和依赖装配
├─ core/                数据库与主题
├─ features/
│  ├─ documents/        文档模型与 Repository
│  ├─ scan/             采集、边缘检测、矫正和滤镜
│  ├─ edit/             多页编辑、OCR、水印和隐私遮挡
│  ├─ ocr/              ML Kit / Mock OCR
│  ├─ export_pdf/       PDF 质量、导出记录和分享
│  └─ home/             文档列表、搜索、收藏和排序
└─ shared/              跨模块预览组件
```

更完整的代码级说明见 [作品集架构说明](docs/portfolio/ARCHITECTURE.md)。

## 技术栈

| 领域 | 实现 |
|---|---|
| 客户端 | Flutter / Dart |
| 本地数据库 | SQLite / sqflite |
| OCR | Google ML Kit Text Recognition（含中文模型） |
| 图像处理 | image |
| PDF | pdf |
| 文件与分享 | path_provider / share_plus |
| Android 工具链 | Android SDK / Gradle |

## 本地运行

环境要求：

- Flutter SDK 3.44 或兼容版本
- Dart 3.4+
- Android SDK
- JDK 17

```powershell
flutter pub get
flutter analyze --no-pub
flutter run
```

构建 Android arm64 debug APK：

```powershell
flutter build apk --debug --target-platform android-arm64
```

默认产物：

```text
build/app/outputs/flutter-apk/app-debug.apk
```

## 当前验证状态

- `flutter analyze --no-pub`：通过
- Android arm64 debug APK：构建通过
- Android 核心扫描链路：已完成多轮真机验证
- 最新像素马赛克/黑色遮挡：待最新 APK 真机回归
- 当前 Windows 环境的 `flutter_tester.exe` 会在测试套件加载前异常退出；测试源码已保留，详见 [STATUS.md](STATUS.md)

## 演示资料

- [Demo 视频脚本](docs/portfolio/DEMO_SCRIPT.md)
- [截图与素材清单](docs/portfolio/SCREENSHOT_CHECKLIST.md)
- [项目状态](STATUS.md)

## 项目边界

当前版本不包含账号、云同步、订阅付费或服务端 OCR。项目重点是移动端本地扫描主链路、端侧图像处理、本地数据可靠性和可维护的功能模块边界。
