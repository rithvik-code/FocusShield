import SafariServices
import Foundation

class ContentBlockerRequestHandler: SFContentBlockerExtensionRequestHandler {
    override func beginRequest(with context: NSExtensionContext) {
        let attachment = NSItemProvider(contentsOf: Bundle.main.url(forResource: "blocklist", withExtension: "json"))!
        let item = NSExtensionItem()
        item.attachments = [attachment]
        context.completeRequest(returningItems: [item], completionHandler: nil)
    }
}
