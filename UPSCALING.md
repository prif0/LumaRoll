# Offline photo upscaling

Open **☰ → AI Upscale** or turn on **AI Upscale 2×** in Export. This uses Core ML on the iPhone. No network access, account or separate model download is needed. It applies to still images, including exported batches. Use the slider to keep more of the source or emphasize sharper edges. Text, faces and small patterns can change. Keep the original when exact details matter.

The source after edits must fit 4096 pixels per side and 12.5 megapixels. The renderer checks these limits before inference. A 4032 × 3024 image becomes 8064 × 6048. Large batches take time and can use significant storage. Cancellation is checked between tiles. Hardware and memory affect performance.

## Model provenance

The app bundles a conversion of the [Real-ESRGAN general v3](https://github.com/xinntao/Real-ESRGAN/releases/tag/v0.2.5.0) weak-denoising checkpoint by Xintao Wang and contributors. [BSD 3-Clause terms](App/RealESRGAN.txt) ship inside the app. The model has 34 convolutions. For a 2× result the converter averages each 2 × 2 set of output subpixels in the final convolution, before clamping. It retains the residual connection and RGB channel order. Each 256 px tile discards a 36 px border, larger than the receptive radius, before stitching. The strength slider blends with a Lanczos enlargement.

To reproduce the model, download both general v3 files listed by Scripts/make_model.py from the release above. Install NumPy and coremltools 8.3.0. Run `python Scripts/make_model.py /path/to/checkpoints`. The script verifies both hashes and reads raw tensor arrays. The checkout includes the converted model, so normal builds do not fetch checkpoints or run Python conversion.

## Testing

The Stage 11 simulator tests run the bundled model on the sample, compare against ordinary resizing and compare a seam with the same pixels predicted inside another tile. Device-specific speed, Neural Engine scheduling and maximum working memory require a physical iPhone.
