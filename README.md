# LumaRoll

A free iPhone photo and video editor. All tools run locally. There are no ads, accounts, subscriptions, watermarks or analytics. The sample image, icon, interface and color recipes were created for this project. This is an independent app.

## Install

Download the **LumaRoll-unsigned** artifact from a successful [Actions run](https://github.com/prif0/LumaRoll/actions), then extract the ZIP. The IPA is built for a physical arm64 iPhone running iOS 17 or newer.

Sign the IPA locally with your preferred tool, such as [Sideloadly](https://sideloadly.io/) or [AltStore Classic](https://altstore.io/). With Sideloadly on Windows, connect the iPhone, select it, drop in LumaRoll.ipa and start signing. Follow the prompts on your own devices. Enable Developer Mode on iPhone if prompted. Never commit your Apple credentials or signing files.

[Free Apple provisioning](https://developer.apple.com/help/account/basics/about-your-developer-account) expires after seven days. Refresh the app before expiry. Keep your signing identity and bundle ID consistent for updates. Deleting the app removes its local project library, so save important exports to Photos or Files first.

## Pro masks for still photos

Choose **Full editor → Pro**. Each layer has its own exposure, highlights, shadows, temperature, contrast, clarity, texture, dehaze and saturation. Tap the half circle for the red mask overlay. Choose **Refine** for feathering, strength, brush and eraser. Layer options include hiding, inverting, duplicating or deleting the selection. Apply commits the stack as a single edit.

- **Canopy** combines a darker background, a bottom gradient, warm light from above, subject texture and eye highlights. Use **+ → Canopy** to replace an existing stack after confirmation.
- **Subject** and **Background** use Apple Vision. When the outline is unavailable the app tries a soft attention mask. You can paint the missing areas.
- **Eyes** tries human landmarks and animal pose detection. Tap the eyes to replace a missed selection with manual points. Tap a manual point again to remove it.
- **Linear** fades from the start to the end of a drag. **Radial** draws a soft circle from the center outward. **Brush** is a freehand mask.
- **Entire edit** profiles carry mask layers. Smart selections run on each new photo. Manual marks keep their positions relative to the upright source. Check the result before saving a batch.

## Edit

- Tap **+** to choose up to 50 photos and clips at a time. Use the bundled Amalfi sample to practice. Tap the grid to reopen projects.
- Open LumaRoll after updating. Select up to 50 screenshots in Photos, tap **Share → LumaRoll**, pick your **Framed** profile and tap **Done**. You get new PNG copies in Photos. See **Photos & Shortcuts** for one-time crop transfer without an App Group. The share extension needs its own signature. See [sharing and signing](SHARING.md) for App Group setup.
- Tap **Import to LumaRoll** in Share and switch to the app to choose an editor or batch action. For direct opening use the [Shortcuts action](SHARING.md).
- Choose **Effects → Effect presets** for seven adjustable textures and light treatments. Undo restores the previous mix.
- Choose **AI Upscale** for a [local 2× photo export](UPSCALING.md) with adjustable detail.
- Open the top-left menu for **Full editor**, **Smart mode**, **Appearance** (Original dark, Deep black, Light charcoal), **Studio & frames**, **Edit profiles** and **Batch Edit**.
- In **Crop → Profiles → Set screenshot edges**, drag the four sides or use the slider. Detect black bars handles solid borders. Use crop starts a fresh crop of the upright source. Save current settings as **Crop only** and name it Framed. In its options, turn on **Use for new photos** in a dedicated roll. Every new photo in that roll gets the profile, so use a separate roll for other photos. The edges scale with image dimensions. Different screenshot layouts may need separate profiles.
- Use **… → Copy edits**, then **Batch Edit**. Choose **Look + crop** to preserve local brush strokes, captions and layout, or **Entire edit** to include them. Profiles save a reusable snapshot. Auto settings adapt to each photo. Timing and audio stay with each clip. The batch preview is for photos.
- Select photos or import with **+**. Use **Show before** to compare. **Done** updates selected projects and saves full-resolution JPEG copies in Photos. Previous edits stay in Versions. **More** offers applying to projects only or exporting without changing projects. Cancelling a batch keeps new imports in the roll.
- Browse 24 **Looks** starting with Riviera, Roma and Apricot. Older saved edits still render with their original profiles.
- Tap the top-left menu and choose **Smart mode**. Use Auto, a brightness or mood, or Low light. Choose **Batch Edit** to apply those choices to photos in this roll. Each photo uses its own light and color readings, keeps its local adjustments and gets a backup in Versions when changed. Return to **Full editor** to fine-tune Adjust and HSL.
- **Looks → Picks** recommends six of those looks based on the subject, lighting and colors. Each starts at a suggested intensity. Use All if you prefer to begin at 100%.
- On a photo open **… → Brush**. Choose Brighten, Darken, Soften, Desaturate or Erase. Set the size and strength before tapping or dragging on the photograph. The colored guide follows your finger and previews the finished change when you lift it. Compare hides the strokes. Apply commits the session as a single undoable edit. You can reopen Brush to erase individual areas. It works on the main photo underneath Studio frames and captions. Only Entire edit transfers strokes. Shared look codes omit them.
- Choose **… → Match photo** to borrow the palette of a reference. Try **Color only** to keep exposure settings, or include light. Compare before applying. The result uses ordinary Adjust and HSL controls and can be undone in one step. The reference is analyzed on the device. Its temporary working copy is removed after analysis and the reference is never added to the roll. This is an approximate match based on color statistics.
- Choose **… → Inspect detail** to zoom, pan and check the preview histogram. Tap **Warnings** to mark near-black pixels in blue and near-white pixels in red. These markers are only on the inspection screen. Percentages refer to the preview, so fine detail may differ in a full-size export.
- Tap the heart beside **Intensity** to pin a look in **Favorites**. Tap it again to remove it.
- Save your own preset with the bookmark. Under **… → My looks**, tap a look to apply it. Use its menu to rename it or choose **Use on new imports**. This stays off until you choose a look. Switch it off from My looks. In the project grid, select several photos and choose a saved look under the wand to apply it with a backup in Versions.
- Use the share icon in **My looks** to send a look code. Codes are readable settings, so pick a name you are comfortable sharing. The code includes color and effects settings. It excludes photo files, crop, light position, project identifiers, overlay text and video timing. To receive a code, choose **Import look code**, paste it, check the preview and save it.
- In **Auto**, tap the percentage to adjust the automatic corrections together. Manual overrides stay in place.
- Open **Adjust → Quick fixes** for eight editable recipes or choose **Pick white balance** and tap a neutral area. The eyedropper ignores clipped or strongly colored samples.
- In **HSL**, use **Mix** to fade all color edits. The menu next to the channel name can keep just that color and fade the rest toward black and white. Choose **Restore all colors** to remove the isolation.
- In **Crop**, the level icon asks Vision to estimate a horizon. Inspect the Angle slider and change it if needed.
- Tap **… → Split view** to slide between matching crops. **… → Versions** saves and restores variations for one project. Swipe a version to delete it. Selecting multiple items and tapping the wand applies Auto to each image and saves the previous edits in Versions.
- In **Export**, tap the resolution to keep the cropped photo at full size or limit the long edge to 2048 or 1080 pixels. Small photos keep their size.
- In **HSL**, tap the eyedropper and then a color in the preview to select the nearest band. If you hit gray, tap a more colorful spot.
- To move local lighting, use **Adjust → Subject → Place light** on a clean canvas. Tap the photo and set the strength. **Recenter** returns to automatic placement. The point follows cropping and rotation.
- Tap **Auto** in Looks. Pick **Darker**, **Balanced** or **Lighter**, then **Soft**, **Natural** or **Bold**. Try **Low light** on an underexposed image. After **Done**, fine-tune any slider under Adjust or HSL. Auto keeps manual overrides, even zero. **Off** keeps your changes and the preset. Opening Auto on an older 1.2 edit switches it to editable controls.
- Auto uses Apple Vision on the device to find a face or likely subject. It falls back to the center when detection is unavailable. The **Subject** slider changes light just around that area. The app asks for no model downloads and sends no photos to a server.
- The bookmark saves a reusable combination of color, adjustments and effects. Find saved looks at the end of the category strip. Auto adapts separately to each project when you paste a style. A video uses the first frame as its reference to keep the grade consistent.
- **Adjust** offers 19 controls. In **HSL**, tap a season to replace the color mix, or scroll past Summer and tap a color to boost that band alone. Choose a swatch to customize its three sliders. Tap the arrow to clear the mix. **Effects** includes grain, dust, light leaks and more.
- Under **Adjust**, Sky changes the upper part of the crop and Foreground changes the lower part. These are graduated exposure controls with a horizontal transition. Use **Split** to place the transition, **Feather** to soften it and **Balance** to estimate both adjustments from the current crop. The preview guides stay out of exports. New Auto edits apply a gentle correction on uncropped, high-contrast scenes with blue sky and no detected face. Saved 1.7 edits retain their settings.
- In **Crop**, tap **Auto Crop** to trim solid black bars from the original edges. For video, choose a representative frame first. Tap again to restore the borders. You can still rotate, mirror, straighten and change the aspect ratio.
- **Studio & frames** offers 21 base layouts including the clean canvas, photographic borders, titles and multi-panel prints. Open **Templates** for 160 ready-to-edit combinations of 16 layouts and ten collections, each with its own print mark, palette and lettering. Choose a canvas, tap a preview and apply it. Existing custom captions are preserved. Multi-photo layouts can draw from up to three other originals in the same roll or use detail crops.
- On a clip, use the **Video** panel for trimming, speed, stop motion and mute. The tool strip scrolls horizontally. Playback and export use the same compositor.
- Press and hold the image outside Crop to compare or tap the comparison button. Undo and redo apply to the current editing session. Edits are saved locally.
- Use the grid, roll menu and **Feed planner** to arrange local grids. Long-press a project to copy edits. Select several and paste color and effects or all visual edits. Clip timing and sound settings stay with each destination. Batch replacement and project deletion have no global undo.
- **Export** saves new files to Photos or the system share sheet. Choose JPEG at 98% quality or lossless PNG. Video is SDR MP4 with a maximum long edge of 3840 pixels. Photo size follows the source and crop. Text and texture layers use up to 3072 pixels on the long edge. This is a single-clip editor. Grids do not publish to social networks.

Keyboard shortcuts on iPhone include Command-L for the library, Command-E for export, Command-Z for undo, Shift-Command-Z for redo and Space for playback. Buttons have accessibility labels and feed positions have non-drag actions.

## Build

The UI is SwiftUI with native iOS 26 glass on playback controls and a solid fallback. The rendering stack uses Core Image, Core Graphics, AVFoundation, ImageIO and PhotoKit. There are no external app runtime dependencies. The generated Xcode project uses [XcodeGen 2.49.1](https://github.com/yonaskolb/XcodeGen/releases/tag/2.49.1) under the MIT license. The generator is fetched only for builds and its checksum is verified.

Run the workflow from the Actions tab or use a Mac with Xcode 26, an installed iPhone simulator, Python 3 and a fresh checkout.

```sh
bash Scripts/project.sh
bash Scripts/test.sh
bash Scripts/package.sh
python3 Scripts/verify.py build/LumaRoll.ipa
```

The Actions workflow packages the device app only after simulator tests pass. It uploads the IPA and SHA-256 plus a separate test report with screenshots. The verification script checks the archive, arm64 Mach-O platform, executable permissions, assets, privacy manifest and absence of provisioning profiles, signatures or test media.

The test clip is synthetic color bars with a silent AAC track and 90° display metadata. It contains no copyrighted music. The sample photo and app icon were made with image generation. Apple’s system fonts and symbols are loaded by the OS.

The [scikit-image sample photographs](https://scikit-image.org/docs/stable/api/skimage.data.html) in Tests are test fixtures only. The astronaut portrait is from NASA and the rocket launch from SpaceX, both public domain. Rachel Michetti contributed coffee and Stefan van der Walt contributed Chelsea under CC0. Files came from [scikit-image v0.25.2](https://github.com/scikit-image/scikit-image/tree/v0.25.2/skimage/data).
