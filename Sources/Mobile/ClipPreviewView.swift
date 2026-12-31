// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Focused quick-look preview for a clip on iPhone and iPad, symmetric with Quick Look on macOS.
/// Never displays concealed, secret, or locked content, offers pinch/double-tap zoom on images (D10),
/// exposes Copy Recognized Text for OCR images (D12), and uses type-aware Edit / Details (D13).
struct ClipPreviewView: View {
    let store: HistoryStore
    let itemID: UUID
    var onDismiss: (() -> Void)?
    var showsOpenDetail = true

    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.pestoSurface) private var ground
    @State private var loaded: Loaded?
    @State private var isChromeHidden = false
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool
    @AppStorage(Setting.lockedCollections) private var lockedCollectionsStored: String

    private var activeCollectionID: UUID? {
        if case let .collection(id) = library.filter.scope { id } else { nil }
    }

    private func isCollectionAllowed(for item: ClipboardItem) -> Bool {
        let lock = appState.secretReveal.collectionLock(locked: lockedCollectionsStored)
        return lock.admits(collectionID: item.collectionID, in: activeCollectionID)
    }

    var body: some View {
        NavigationStack {
            Group {
                if appState.isHistoryLocked {
                    ContentUnavailableView("History Locked", systemImage: "lock")
                } else if let item = store.item(for: itemID), appState.canUseBeforeExpiry(item) {
                    preview(for: item)
                } else {
                    ContentUnavailableView("Clip Deleted", systemImage: "trash")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .bottom) { LibraryBanners(messagesOnly: true) }
            .sheet(item: fillBinding) { request in
                SnippetFillSheet(request: request).presentationDetents([.medium, .large])
            }
        }
        .presentationSizing(.page)
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked {
                loaded = nil
                isChromeHidden = false
                onDismiss?()
            }
        }
    }

    /// Copy on a snippet asks its questions here: the library and the detail are under this preview and cannot present.
    private var fillBinding: Binding<SnippetFillRequest?> {
        Binding(get: { appState.pendingFill }, set: { appState.pendingFill = $0 })
    }

    private func preview(for item: ClipboardItem) -> some View {
        let concealment = appState.secretReveal.concealment(for: item)
        let collectionAllowed = isCollectionAllowed(for: item)
        let allowed = item.sensitivityRaw == nil && !concealment.isConcealed && collectionAllowed
        let key = LoadKey(item: item, allowed: allowed, linkPreviews: linkPreviews)
        let current = loaded?.matching(key)
        let isImage = allowed && item.type == .image
        return Group {
            if !collectionAllowed {
                ContentUnavailableView("Collection Locked", systemImage: "lock")
            } else if !allowed {
                ContentUnavailableView("Clip Hidden", systemImage: "eye.slash")
            } else if item.type == .image {
                imagePreview(for: item, picture: current?.imagePicture)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if item.type == .url, linkPreviews, let linkPicture = current?.picture {
                            Image(uiImage: linkPicture)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 280)
                                .clipShape(.rect(cornerRadius: 12))
                                .accessibilityHidden(true)
                        }
                        ClipBodyView(
                            item: item, content: current?.content, concealment: concealment,
                            revealedText: nil, showsOpenLink: true
                        )
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background((isImage && isChromeHidden ? Color.black : ground).ignoresSafeArea())
        .accessibilityIdentifier(MobileAccessibilityID.clipPreview)
        .navigationTitle(isChromeHidden ? "" : item.type.presentation.label)
        .toolbar { toolbar(item, concealment: concealment, content: current?.content) }
        .toolbar(isImage && isChromeHidden ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(isImage && isChromeHidden)
        .task(id: key) { await loadPreview(for: item, key: key, allowed: allowed) }
    }

    private func loadPreview(for item: ClipboardItem, key: LoadKey, allowed: Bool) async {
        loaded = nil
        isChromeHidden = false
        guard allowed, !appState.isHistoryLockedNow(), let container = appState.historyContainer else { return }
        if item.type == .image {
            let picture = await CardMedia.picture(
                itemID: key.id,
                byteSize: item.byteSize,
                container: container,
                maxPixel: 4096,
                frames: Motion.reduceMotion ? nil : .detail,
                allowsBackdrop: false
            )
            guard canPublish(key) else { return }
            loaded = Loaded(key: key, content: nil, imagePicture: picture)
            return
        }
        let isLink = item.type == .url
        let content = await ClipContent.load(itemID: key.id, container: container)
        guard canPublish(key) else { return }
        loaded = Loaded(key: key, content: content)
        if isLink, key.linkPreviews {
            let picture = await CardMedia.linkPicture(for: key.id)
            guard canPublish(key) else { return }
            loaded?.picture = picture
        }
    }

    @ViewBuilder
    private func imagePreview(for item: ClipboardItem, picture: CardMedia.Picture?) -> some View {
        let label = PictureLabel.make(
            width: item.pixelWidth,
            height: item.pixelHeight,
            recognizedText: RecognizedText.hasText(item) ? item.displayPreviewText : nil
        )
        if let picture {
            ZoomableImagePreview(
                image: picture.image,
                animation: Motion.reduceMotion ? nil : picture.animation,
                accessibilityLabel: label,
                isChromeHidden: isChromeHidden,
                onToggleChrome: {
                    withAnimation(Motion.animation(.pestoQuick)) {
                        isChromeHidden.toggle()
                    }
                }
            )
            .ignoresSafeArea()
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func canPublish(_ key: LoadKey) -> Bool {
        guard !Task.isCancelled, !appState.isHistoryLockedNow(),
              let item = store.item(for: key.id), appState.canUseBeforeExpiry(item) else { return false }
        let allowed = item.sensitivityRaw == nil
            && !appState.secretReveal.concealment(for: item).isConcealed
            && isCollectionAllowed(for: item)
        return key == LoadKey(item: item, allowed: allowed, linkPreviews: linkPreviews)
    }

    struct LoadKey: Hashable {
        let id: UUID
        let revision: String
        let allowed: Bool
        let linkPreviews: Bool
        let fetched: Bool
        let previewVersion: Int

        init(item: ClipboardItem, allowed: Bool, linkPreviews: Bool) {
            id = item.id
            revision = item.contentHash
            self.allowed = allowed
            self.linkPreviews = linkPreviews
            fetched = item.linkPreviewFetched
            previewVersion = item.linkPreviewVersion
        }
    }

    struct Loaded {
        let key: LoadKey
        let content: ClipContent?
        var picture: UIImage?
        var imagePicture: CardMedia.Picture?

        func matching(_ key: LoadKey) -> Self? {
            self.key == key ? self : nil
        }
    }

    @ToolbarContentBuilder
    private func toolbar(
        _ item: ClipboardItem,
        concealment: CardConcealment,
        content: ClipContent?
    )
    -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done") {
                if let onDismiss {
                    onDismiss()
                } else {
                    library.previewClipID = nil
                }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Copy", systemImage: "doc.on.doc") {
                Task {
                    guard await appState.copyAsync(item) else { return }
                    library.didCopy(item.id)
                    Announcer.announce(String(localized: "Copied"))
                }
            }
            if item.type == .image, !concealment.isConcealed, isCollectionAllowed(for: item),
               appState.copyOffer(for: item).offersRecognizedText
            {
                Button("Copy Recognized Text", systemImage: "text.viewfinder") {
                    Task { await appState.copyRecognizedText(of: item) }
                }
            }
            if !concealment.isConcealed, item.sensitivityRaw == nil {
                if item.type == .image, let container = appState.historyContainer {
                    ShareLink(
                        item: DeferredPictureTransfer.make(for: item, container: container, appState: appState),
                        preview: SharePreview(item.type.presentation.label)
                    )
                } else if let content {
                    ShareLink(item: ClipTransfer(content: content), preview: SharePreview(item.type.presentation.label))
                }
            }
        }
        if showsOpenDetail {
            if #available(iOS 26, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItem(placement: .primaryAction) {
                let isEditable = appState.canEditText(item)
                Button(
                    isEditable ? "Edit" : "Details",
                    systemImage: isEditable ? "pencil" : "info.circle"
                ) {
                    library.openFromPreview(item.id, forTyping: isEditable)
                }
            }
        }
    }
}

/// Native Photos-style zoomable image canvas backed by `UIScrollView` (1x-5x pinch-to-zoom, pan when zoomed,
/// double-tap 1x/2.5x zoom centered at tap point, and single-tap chrome toggle; D10).
private struct ZoomableImagePreview: UIViewRepresentable {
    let image: UIImage
    let animation: GIFFrames.Animation?
    let accessibilityLabel: String
    let isChromeHidden: Bool
    let onToggleChrome: () -> Void

    func makeUIView(context _: Context) -> ZoomableImageScrollView {
        ZoomableImageScrollView()
    }

    func updateUIView(_ view: ZoomableImageScrollView, context _: Context) {
        view.onToggleChrome = onToggleChrome
        view.configure(
            image: image,
            animation: animation,
            accessibilityLabel: accessibilityLabel,
            isChromeHidden: isChromeHidden
        )
    }

    static func dismantleUIView(_ view: ZoomableImageScrollView, coordinator _: ()) {
        view.tearDown()
    }
}

private final class ZoomableImageScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = AnimatedImageView()
    private var lastBoundsSize: CGSize = .zero
    private var currentImageID: ObjectIdentifier?
    private var currentAnimationID: UUID?
    private var isChromeHidden = false
    var onToggleChrome: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1.0
        maximumZoomScale = 5.0
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .clear

        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.isAccessibilityElement = true
        imageView.accessibilityTraits = .image
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    func configure(
        image: UIImage,
        animation: GIFFrames.Animation?,
        accessibilityLabel: String,
        isChromeHidden: Bool
    ) {
        self.isChromeHidden = isChromeHidden
        imageView.accessibilityLabel = accessibilityLabel
        let actionName = isChromeHidden ? String(localized: "Show Controls") : String(localized: "Hide Controls")
        imageView.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: actionName) { [weak self] _ in
                self?.onToggleChrome?()
                return true
            }
        ]
        let imageID = ObjectIdentifier(image)
        if let animation {
            if currentAnimationID != animation.id {
                currentAnimationID = animation.id
                currentImageID = imageID
                imageView.configure(with: animation)
                resetLayout()
            }
        } else if currentImageID != imageID || currentAnimationID != nil {
            currentAnimationID = nil
            currentImageID = imageID
            imageView.stopStreaming()
            imageView.image = image
            resetLayout()
        }
    }

    func tearDown() {
        imageView.stopStreaming()
        imageView.image = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size.width > 0, bounds.size.height > 0 else { return }
        if lastBoundsSize != bounds.size {
            lastBoundsSize = bounds.size
            resetLayout()
        } else {
            centerImageView()
        }
    }

    private func resetLayout() {
        guard bounds.size.width > 0, bounds.size.height > 0 else { return }
        setZoomScale(1.0, animated: false)
        let imageSize = imageView.image?.size ?? bounds.size
        let fitted = fittedSize(for: imageSize, in: bounds.size)
        imageView.frame = CGRect(origin: .zero, size: fitted)
        contentSize = fitted
        centerImageView()
    }

    private func fittedSize(for imageSize: CGSize, in containerSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return containerSize }
        let widthRatio = containerSize.width / imageSize.width
        let heightRatio = containerSize.height / imageSize.height
        let scale = min(widthRatio, heightRatio)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    private func centerImageView() {
        let offsetX = max(0, (bounds.width - contentSize.width) * 0.5)
        let offsetY = max(0, (bounds.height - contentSize.height) * 0.5)
        imageView.center = CGPoint(
            x: contentSize.width * 0.5 + offsetX,
            y: contentSize.height * 0.5 + offsetY
        )
    }

    func viewForZooming(in _: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_: UIScrollView) {
        centerImageView()
    }

    override func accessibilityPerformEscape() -> Bool {
        guard isChromeHidden else { return super.accessibilityPerformEscape() }
        onToggleChrome?()
        return true
    }

    @objc
    private func handleSingleTap() {
        guard !UIAccessibility.isVoiceOverRunning else { return }
        onToggleChrome?()
    }

    @objc
    private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        let animated = !Motion.reduceMotion
        if zoomScale > 1.05 {
            setZoomScale(1.0, animated: animated)
            return
        }
        let targetScale: CGFloat = 2.5
        let location = gesture.location(in: imageView)
        let width = bounds.width / targetScale
        let height = bounds.height / targetScale
        let rect = CGRect(x: location.x - width * 0.5, y: location.y - height * 0.5, width: width, height: height)
        zoom(to: rect, animated: animated)
    }
}
