# LumaRoll 1.13
Run bash Scripts/project.sh on macOS and open the generated Xcode project. Choose your team for both targets and enable the same App Group (group.app.prif0.lumaroll) for both. If your team uses another group, change it in Config/Shared.entitlements, Shared/ShareProfiles.swift. Sign both targets. Without group provisioning remove the entitlements setting from both targets to use copy and paste.

Open LumaRoll once after updating, then select up to 50 screenshots in Photos. Choose Share → LumaRoll. Choose Framed, check the preview, and tap Done. This saves a new full-resolution PNG per selected photo. The originals stay in Photos. No photos are imported into the editor by Done. The add-only permission is requested on save. Multi-photo layouts linked to other projects remain in the editor.

Without shared App Group access, use Edit profiles → ••• → Copy crop for Photos. Share the screenshots and paste the crop in the extension. If profiles are already visible, use ••• → Add a crop profile. A pasted crop only includes its name and crop settings. The extension remembers it until removed. Copy it again after changing the crop.

To import an original into the editor, share one still photo from Photos. Use ••• → Add original to LumaRoll, then open the editor and check for one new project. Relaunch and verify no duplicate. Without a group choose Copy photo and paste via Photos & Shortcuts within five minutes. The clipboard option replaces the current clipboard.

For direct opening create Edit in LumaRoll in Shortcuts. Show in Share Sheet, accept Images, add Open File with Shortcut Input and choose LumaRoll. Try a single JPEG, PNG and HEIC separately. Verify original and prior edits remain intact.
