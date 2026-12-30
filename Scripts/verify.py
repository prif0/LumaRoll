"""Validate a device IPA without relying on Xcode's build-success exit code."""
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import sys
import zipfile


def verify(path):
    with zipfile.ZipFile(path) as zf:
        names = set(zf.namelist())
        assert zf.testzip() is None, "CRC failure"
        assert all(p.startswith("Payload/") and ".." not in p.split("/") for p in names)
        prefix = "Payload/LumaRoll.app/"
        info = plistlib.loads(zf.read(prefix + "Info.plist"))
        assert info["CFBundleIdentifier"] == "app.prif0.lumaroll"
        assert info["CFBundlePackageType"] == "APPL"
        assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
        assert "NSPhotoLibraryAddUsageDescription" in info
        assert info["MinimumOSVersion"] == "17.0"
        assert info["UIDeviceFamily"] == [1], f'Unexpected device family {info["UIDeviceFamily"]}'
        assert prefix + "Assets.car" in names
        assert prefix + "Amalfi.png" in names
        assert prefix + "RealESRGAN.txt" in names
        assert any(p.startswith(prefix + "PhotoDetail.mlmodelc/") for p in names)
        assert prefix + "Waifu2x.txt" in names
        assert any(p.startswith(prefix + "PhotoNatural.mlmodelc/") for p in names)
        assert not any(".mlmodelc/" in p and "PlugIns/" in p and "SubjectMatte" not in p for p in names)
        assert prefix + "PrivacyInfo.xcprivacy" in names
        assert not any("_CodeSignature/" in p or p.endswith((".mobileprovision", ".p12", ".xctest", ".mp4")) for p in names)
        extension = prefix + "PlugIns/LumaRollShare.appex/"
        for target in [prefix, extension]:
            assert any(p.startswith(target+"SubjectMatte.mlmodelc/") and p.endswith(".weights") for p in names)
            assert target+"U2Net.txt" in names and target+"rembg.txt" in names
        share = plistlib.loads(zf.read(extension+"Info.plist"))
        assert share["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".share"
        assert share["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.share-services"
        assert share["NSPhotoLibraryAddUsageDescription"]
        rule = share["NSExtension"]["NSExtensionAttributes"]["NSExtensionActivationRule"]
        assert rule["NSExtensionActivationSupportsImageWithMaxCount"] == 50
        for key in ["CFBundleVersion", "CFBundleShortVersionString", "CFBundleSupportedPlatforms"]:
            assert share[key] == info[key], key
        assert info["CFBundleDocumentTypes"][0]["LSItemContentTypes"] == ["public.image"]
        payload = zf.read(extension + share["CFBundleExecutable"])
        assert struct.unpack_from("<II",payload) == (0xfeedfacf,0x0100000c)
        pos = 32
        for _ in range(struct.unpack_from("<I",payload,16)[0]):
            kind, size = struct.unpack_from("<II",payload,pos)
            assert kind != 0x1d and 8 <= size <= len(payload) - pos
            pos += size
        executable = prefix + info["CFBundleExecutable"]
        assert (zf.getinfo(executable).external_attr >> 16) & 0o111, "Executable bit missing"
        binary = zf.read(executable)
        magic, cpu, _, kind, ncmds, _, _, _ = struct.unpack_from("<8I", binary)
        assert (magic, cpu, kind) == (0xfeedfacf, 0x0100000c, 2), "Expected arm64 Mach-O app"
        offset, ios = 32, False
        for _ in range(ncmds):
            cmd, length = struct.unpack_from("<II", binary, offset)
            assert length >= 8 and offset + length <= len(binary)
            assert cmd != 0x1d, "Unexpected code signature"
            if cmd == 0x32:
                ios = struct.unpack_from("<I", binary, offset + 8)[0] == 2
            offset += length
        assert ios, "Not built for physical iOS"
        return dict(identifier=info["CFBundleIdentifier"], version=info["CFBundleShortVersionString"],
                    minimum_ios=info["MinimumOSVersion"], platform="iphoneos", architecture="arm64",
                    signed=False, entries=len(names), bytes=path.stat().st_size,
                    sha256=hashlib.sha256(path.read_bytes()).hexdigest())


if __name__ == "__main__":
    print(json.dumps(verify(Path(sys.argv[1])), indent=2))
