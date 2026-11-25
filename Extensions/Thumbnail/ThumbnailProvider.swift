import ImmijCore
import QuickLookThumbnailing

final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, (any Error)?) -> Void) {
        do {
            let reader = try SpriteReader(wrapper: FileWrapper(url: request.fileURL))
            let size = FinderPreview.thumbnailSize(for: reader.size, in: request.maximumSize, scale: request.scale)
            let image = try FinderPreview.thumbnail(reader, pixels: CGSize(width: size.width * request.scale, height: size.height * request.scale))
            let reply = QLThumbnailReply(contextSize: size) { (context: CGContext) -> Bool in
                context.interpolationQuality = .none
                // The context is already in pixels, whatever the scale.
                context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
                return true
            }
            handler(reply, nil)
        } catch {
            handler(nil, FinderPreview.portableError(error))
        }
    }
}
