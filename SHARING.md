# LumaRoll 1.12
Run bash Scripts/project.sh on macOS and open the generated Xcode project. Choose your team for both targets and enable the same App Group (group.app.prif0.lumaroll) for both. If your team uses another group, change it in Config/Shared.entitlements, App/ShareHelp.swift and Share/ShareViewController.swift. Sign both targets. Without group provisioning remove the entitlements setting from both targets to use copy and paste.

Test with one still photo from Photos. Share to LumaRoll, add, then open the editor and check for one new project. Relaunch and verify no duplicate. Without a group choose Copy photo and paste via Photos & Shortcuts within five minutes. The clipboard option replaces the current clipboard.

For direct opening create Edit in LumaRoll in Shortcuts. Show in Share Sheet, accept Images, add Open File with Shortcut Input and choose LumaRoll. Try a single JPEG, PNG and HEIC separately. Verify original and prior edits remain intact.
