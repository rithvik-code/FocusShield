import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/hosts_matcher.dart';

class FilteredWebView extends StatefulWidget {
  const FilteredWebView({super.key, required this.url, required this.matcher});

  final String url;
  final HostsMatcher matcher;

  @override
  State<FilteredWebView> createState() => _FilteredWebViewState();
}

class _FilteredWebViewState extends State<FilteredWebView> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          final host = Uri.tryParse(req.url)?.host ?? '';
          if (widget.matcher.shouldBlock(host)) {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..addJavaScriptChannel('FocusShield', onMessageReceived: (_) {})
      ..loadRequest(Uri.parse(widget.url));
    // Inject cosmetic filtering after page load.
    _controller.setNavigationDelegate(NavigationDelegate(
      onPageFinished: (_) => _injectCosmeticFilter(),
      onNavigationRequest: (req) {
        final host = Uri.tryParse(req.url)?.host ?? '';
        if (widget.matcher.shouldBlock(host)) return NavigationDecision.prevent;
        return NavigationDecision.navigate;
      },
    ));
  }

  Future<void> _injectCosmeticFilter() async {
    const js = r'''
      (function(){
        const selectors = ['[id*="ad"]','[class*="ad-"]','[class*="ads"]','iframe[src*="doubleclick"]','iframe[src*="googlesyndication"]'];
        function clean(){ selectors.forEach(s=>{ document.querySelectorAll(s).forEach(e=>e.remove()); }); }
        clean();
        new MutationObserver(clean).observe(document.documentElement,{childList:true,subtree:true});
      })();
    ''';
    await _controller.runJavaScript(js);
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}
