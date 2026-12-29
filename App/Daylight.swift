import CoreImage

extension PreviewEngine {
    func balance(_ image: CIImage, crop: Crop) -> Daylight {
        Daylight.read(RenderPlan(edit: Edit(crop: crop), input: image.extent.size).crop(image))
    }
}

extension Studio {
    func balanceRegions() async {
        guard let source, let project = current, editable else { return }
        pausePlayback()
        let lighting = await PreviewEngine.shared.balance(source, crop: project.edit.crop)
        guard !Task.isCancelled, project.id == current?.id, project.edit == edit else { return }
        guard abs(lighting.gap) >= 0.045 else { flash("Light is already even"); return }
        change {
            $0[.sky] = lighting.sky
            $0[.foreground] = lighting.foreground
            $0.splitHeight = lighting.position
        }
        flash("Balanced upper and lower light")
    }
}
