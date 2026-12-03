# Android 离线抠图模型

`u2netp.onnx` 来自 rembg 的 `v0.0.0` 发布制品，共 4,574,861 字节。应用使用随 APK 分发的文件。校验过的 SHA-256 为 `309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8`。上游校验用的 MD5 为 `8e83ca70e441ab06c318d82300c84806`。[模型下载](https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx) [rembg 制品配置](https://github.com/danielgatis/rembg/blob/v2.0.67/rembg/sessions/u2netp.py#L49-L56)

U²-Net 由 Xuebin Qin 等作者发布。上游项目采用 Apache License 2.0，本目录保存了该许可的完整副本。[作者仓库](https://github.com/xuebinqin/U-2-Net) [许可原文](https://github.com/xuebinqin/U-2-Net/blob/master/LICENSE)

推理使用 320×320 RGB 图像，按全图峰值和各通道均值、标准差归一化。首个融合输出用于生成前景遮罩。[配套输入处理](https://github.com/danielgatis/rembg/blob/v2.0.67/rembg/sessions/base.py#L46-L59)
