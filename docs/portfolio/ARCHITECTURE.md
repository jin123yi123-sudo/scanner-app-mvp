# Scanner App 作品集架构说明

## 架构目标

Scanner App 采用功能分层与 Repository 模式，目标是让扫描、OCR、PDF 和存储实现可以独立替换，同时避免 Flutter 页面直接依赖 SQLite、ML Kit 或图像算法细节。

## 依赖方向

```mermaid
flowchart LR
    P["Presentation"] --> D["Domain contracts & models"]
    I["Infrastructure"] --> D
    I --> SDK["ML Kit / image / pdf / sqflite"]
```

Presentation 负责界面状态和用户操作；Domain 定义模型、Repository 和服务契约；Infrastructure 负责数据库、文件系统和第三方 SDK。

## 核心数据流

```mermaid
sequenceDiagram
    actor User
    participant UI as Flutter UI
    participant Scan as Scan Services
    participant Repo as DocumentRepository
    participant DB as SQLite
    participant OCR as ML Kit OCR
    participant PDF as PDF Export

    User->>UI: 拍照或选择图片
    UI->>Scan: 边缘检测、矫正、增强
    Scan-->>UI: 处理后的扫描页
    UI->>Repo: 保存文档与页面
    Repo->>DB: 持久化元数据
    User->>UI: 识别文字
    UI->>OCR: 处理后的页面图像
    OCR-->>Repo: 页面级 OCR 结果
    User->>UI: 导出
    UI->>PDF: 页面、编辑操作和质量设置
    PDF-->>User: 本地 PDF / 系统分享
```

## 关键设计决策

### Repository 双实现

`DocumentRepository` 同时具有 SQLite 与内存实现。页面只依赖接口，因此真实存储和轻量运行环境可以复用同一业务流程。

### 图像来源优先级

OCR、预览和 PDF 优先使用当前处理后的页面图像，避免裁剪或滤镜完成后又回退到原图。处理链路保留原图，派生结果通过页面模型引用。

### 页面级隔离

OCR 结果、马赛克、水印和搜索命中均关联 `pageId`。多页切换时重新加载对应页面数据，降低串页风险。

### 非破坏性隐私编辑

马赛克操作只保存归一化矩形和样式。`PageEditRenderService` 在预览或导出时生成工作副本，不覆盖扫描文件。像素马赛克和黑色遮挡因此可以删除、重做，并在 PDF 中保持一致。

### 平台差异收敛

Android 接入 ML Kit 与本地文件系统；Web 使用 Mock OCR 和兼容文件选择。平台差异放在 infrastructure/factory 层，不扩散到业务页面。

## 数据模型

```mermaid
erDiagram
    DOCUMENT ||--o{ SCAN_PAGE : contains
    DOCUMENT ||--o{ OCR_RESULT : owns
    DOCUMENT ||--o{ EXPORT_RECORD : exports
    SCAN_PAGE ||--o| OCR_RESULT : recognizes
    SCAN_PAGE ||--o{ PAGE_EDIT_OPERATION : edits
```

SQLite 管理结构化数据；图片和 PDF 保存在本地文件系统。应用不依赖账号或后端服务。

## 质量与回退策略

- 自动边缘检测失败时回退到安全矩形并允许手动四角调整。
- OCR 使用 `filtered > corrected > cropped > original` 的可用输入优先级。
- PDF 图片读取失败时生成可识别的占位页，而不是让整个导出崩溃。
- 页面编辑渲染失败时预览回退原扫描图。
- 旧版无样式字段的马赛克数据按黑色遮挡处理。

## 可继续演进

- OCR 文字框坐标与扫描页区域高亮
- 可搜索 PDF 文字层
- 更强的版面分析与表格识别
- 原图统一归档到应用私有目录
- 自动化真机截图和性能基准

