import WebKit

final class FilteredWebView: WKWebView {
    private let blockedHosts: Set<String>

    init(blockedHosts: Set<String>) {
        self.blockedHosts = blockedHosts
        let config = WKWebViewConfiguration()
        super.init(frame: .zero, configuration: config)
        navigationDelegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    private func isBlocked(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return blockedHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

extension FilteredWebView: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if isBlocked(navigationAction.request.url?.host) {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let js = """
        (function(){const s=['[id*="ad"]','[class*="ad-"]','iframe[src*="doubleclick"]'];function c(){s.forEach(x=>document.querySelectorAll(x).forEach(e=>e.remove()));}c();new MutationObserver(c).observe(document.documentElement,{childList:true,subtree:true});})();
        """
        evaluateJavaScript(js, completionHandler: nil)
    }
}
