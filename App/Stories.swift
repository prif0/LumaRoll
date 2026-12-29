import UIKit
import SwiftUI
import CoreImage

struct Story: Identifiable, Equatable {
    static let layouts: [Layout] = [.white, .instant, .negative, .film, .cinema, .viewfinder,
        .stamp, .cover, .spread, .triptych, .contact, .polaroids, .circle, .arch, .torn, .gallery]
    let series: StorySeries
    let slot: Int
    var id: String { "\(series.rawValue)-\(slot)" }
    var layout: Layout { Story.layouts[slot] }
    var title: String { series.setting.captions[slot] }
    var design: Design {
        let setting = series.setting
        var result = Design.template(layout, keeping: title)
        result.series = series
        result.mat = setting.mat
        result.face = setting.type
        result.ink = .white
        result.size = 6.3
        result.shadow = true
        switch layout {
        case .instant, .gallery:
            result.ink = result.mat.foreground == UIColor.white ? .white : .charcoal
            result.shadow = false
            result.y = 0.905
        case .cover:
            result.size = 12
            result.y = 0.119
        case .stamp:
            result.y = 0.791
            result.size = 5.0
        case .cinema:
            result.ink = result.mat.foreground == UIColor.white ? .white : .charcoal
            result.shadow = false
            result.y = 0.948
            result.size = 4.7
        case .circle:
            result.ink = result.mat.foreground == UIColor.white ? .white : .charcoal
            result.y = 0.963
            result.size = 3.4
            result.shadow = false
        case .triptych, .contact, .spread, .polaroids:
            result.y = 0.851
            result.size = 4.8
        case .viewfinder: result.y = 0.776
        default: result.y = 0.757
        }
        return result
    }

    func apply(to previous: Edit, ratio: Aspect) -> Edit {
        var result = previous
        var next = design
        let old = previous.design
        let oldDefault: String
        if let previousSeries = old.series, let index = Self.layouts.firstIndex(of: old.layout) {
            oldDefault = Story(series: previousSeries, slot: index).title
        } else { oldDefault = Design.template(old.layout, keeping: "").text }
        if !old.text.isEmpty && old.text != oldDefault { next.text = old.text }
        if next.layout.canCombine {
            next.extraID = old.extraID
            next.thirdID = old.thirdID
            next.fourthID = old.fourthID
        }
        result.design = next
        result.crop.aspect = ratio
        return result
    }
}

struct TemplatePicker: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var series = StorySeries.voyage
    @State private var aspect = Aspect.portrait
    @State private var selected: Story?
    @State private var reduced: CIImage?
    @State private var error: String?
    private var stories: [Story] { Story.layouts.indices.map { Story(series: series, slot: $0) } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 9) {
                Picker("Canvas", selection: $aspect) {
                    ForEach([Aspect.portrait, .story, .square, .original]) { size in Text(size.rawValue).tag(size) }
                }.pickerStyle(.segmented).padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(StorySeries.allCases) { item in
                            TabText(item.rawValue, item == series) { series = item; selected = nil }
                                .accessibilityIdentifier("collection-\(item.rawValue)")
                        }
                    }.padding(.horizontal, 18)
                }
                if let reduced {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 144, maximum: 260), spacing: 14)], spacing: 20) {
                            ForEach(stories) { story in
                                Button { selected = story } label: {
                                    templateCell(story, reduced)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("story-\(story.slot)")
                                .accessibilityLabel(story.title)
                                .accessibilityAddTraits(selected == story ? .isSelected : [])
                            }
                        }.padding(.horizontal, 18).padding(.vertical, 7)
                    }.id(series)
                } else if let error {
                    ContentUnavailableView("Preview unavailable", systemImage: "photo", description: Text(error))
                } else { Spacer(); ProgressView(); Spacer() }
            }
            .background(Palette.base.ignoresSafeArea())
            .navigationTitle("Templates").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        if let selected { studio.set(selected.apply(to: studio.edit, ratio: aspect)) }
                        dismiss()
                    }.disabled(selected == nil).accessibilityIdentifier("apply-template")
                }
            }
            .task {
                guard let source = studio.source else { return }
                let factor = min(1, 440 / max(source.extent.width, source.extent.height))
                let target = CGSize(width: max(1, round(source.extent.width * factor)),
                                    height: max(1, round(source.extent.height * factor)))
                do {
                    let bitmap = try await PreviewEngine.shared.bitmap(source.sized(target))
                    reduced = CIImage(cgImage: bitmap)
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func templateCell(_ story: Story, _ source: CIImage) -> some View {
        let recipe = story.apply(to: studio.edit, ratio: aspect)
        return VStack(alignment: .leading, spacing: 8) {
            StoryPreview(source: source, recipe: recipe)
                .overlay {
                    if selected == story {
                        RoundedRectangle(cornerRadius: 5).stroke(Palette.gold, lineWidth: 2).padding(-3)
                    }
                }
            Text(story.title).font(.subheadline.weight(.medium)).lineLimit(1)
                .foregroundStyle(selected == story ? Palette.gold : Palette.ink)
        }.contentShape(Rectangle())
    }
}

private struct StoryPreview: View {
    @EnvironmentObject var studio: Studio
    let source: CIImage
    let recipe: Edit
    @State private var preview: CGImage?
    @State private var failed = false
    var body: some View {
        let size = recipe.crop.outputSize(for: source.extent.size)
        Rectangle().fill(Palette.tile)
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .overlay {
                if let preview { Image(decorative: preview, scale: 1).resizable().scaledToFit() }
                else if failed { Image(systemName: "photo.badge.exclamationmark") }
                else { ProgressView() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .task(id: recipe) {
                guard var item = studio.current else { return }
                preview = nil
                failed = false
                item.edit = recipe
                do {
                    let rendered = try await PreviewEngine.shared.preview(source, project: item, store: studio.store,
                                                                          projects: studio.projects, time: studio.playhead)
                    if !Task.isCancelled { preview = rendered }
                } catch { if !Task.isCancelled { failed = true } }
            }
    }
}
