# LumaRoll 1.15
Run bash Scripts/project.sh on macOS and open the generated Xcode project. Choose your team for both targets and enable the same App Group (group.app.prif0.lumaroll) for both. If your team uses another group, change it in Config/Shared.entitlements, Shared/ShareProfiles.swift. Sign both targets. Without group provisioning remove the entitlements setting from both targets to use copy and paste.

Open LumaRoll once after updating, then select up to 50 screenshots in Photos. Choose Share → LumaRoll. Choose Framed, check the preview, and tap Done. This saves a new full-resolution PNG per selected photo. The originals stay in Photos. No photos are imported into the editor by Done. The add-only permission is requested on save. Multi-photo layouts linked to other projects remain in the editor.

Without shared App Group access, use Edit profiles → ••• → Copy crop for Photos. Share the screenshots and paste the crop in the extension. If profiles are already visible, use ••• → Add a crop profile. A pasted crop only includes its name and crop settings. The extension remembers it until removed. Copy it again after changing the crop.

For an editable batch, choose **Import to LumaRoll** and switch back to the app. The originals arrive together. Tap **Apply Framed** to review the new selection before Done. If you see **Copy for LumaRoll**, tap it, switch to LumaRoll and tap **Paste** on the editor. This transfer replaces the clipboard, stays on this device for up to ten minutes and supports up to 24 MB total. A new app install may need to be opened once before direct import is available.

If Import appears to work but the photos are missing, reopen Share, tap **••• → Copy for LumaRoll instead**, then switch to LumaRoll and tap **Paste**. The manual Paste control under **☰ → Photos & Shortcuts** also works. For larger transfers, use + or the shortcut below.

## Open the app directly from Photos

In Shortcuts, create a shortcut with **Show in Share Sheet** turned on. Accept Images. Add **Edit Photos in LumaRoll** and set Images to Shortcut Input. Choose this shortcut from Share in Photos to open the app with the selected images. This path works without a shared container. The standard iOS Share extension cannot foreground its containing app.
