# Local subject selection

Pro asks Apple Vision for a foreground instance mask of the upright image. When that is unavailable, it runs a bundled Core ML version of [U²-NetP](https://github.com/xuebinqin/U-2-Net). A soft attention map is the last automatic option. The editor also provides a manual brush and eraser. Eyes use separate face landmarks or animal pose estimates and can be placed by hand.

The U²-NetP model is by Xuebin Qin and collaborators. This version was converted for LumaRoll from the [rembg ONNX release](https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx). The [Apache 2.0 text](App/U2Net.txt) and [rembg MIT notice](App/rembg.txt) ship in the app and extension. The conversion implements input normalization, resolves fixed 320 × 320 spatial sizes and retains the fused grayscale output. No model is fetched at runtime.

To reproduce the offline model, install NumPy, onnx 1.17.0 and coremltools 8.3.0. Run `python Scripts/make_subject.py /path/to/u2netp.onnx`. The converter checks the pinned source hash before parsing the graph. The simulator tests check for foreground and background coverage on two public fixtures. Detection quality can vary with framing, light and scene complexity.
