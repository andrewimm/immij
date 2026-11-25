import ImmijCore
import QuickLookUI
import UniformTypeIdentifiers

/// Quick Look as a small web page: the only data-based preview that can play an animation
/// with hard pixel edges.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let box = CGSize(width: 760, height: 620)
        let page: FinderPreview.Page
        do {
            page = try FinderPreview.page(SpriteReader(wrapper: FileWrapper(url: request.fileURL)), box: box)
        } catch {
            throw FinderPreview.portableError(error)
        }
        let reply = QLPreviewReply(dataOfContentType: .html, contentSize: box) { _ in Data(page.html.utf8) }
        reply.stringEncoding = .utf8
        reply.title = request.fileURL.deletingPathExtension().lastPathComponent
        reply.attachments = [FinderPreview.Page.imageID: QLPreviewReplyAttachment(data: page.image, contentType: .png)]
        return reply
    }
}
