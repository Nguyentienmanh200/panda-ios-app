import UIKit
import WebKit

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {

    // MARK: - Configuration
    private let baseURLString = "https://pandadev.site"
    private let manifestEndpoint = "https://pandadev.site/ajax/live_ui.php?action=app_manifest"
    private let allowedInternalHosts = ["pandadev.site", "www.pandadev.site", "dvpanda.site"]

    // MARK: - UI Elements
    private var webView: WKWebView!
    private let refreshControl = UIRefreshControl()
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let offlineOverlay = UIView()
    private var progressObservation: NSKeyValueObservation?
    private var isDarkThemeActive: Bool = false
    private var hasPromptedUpdateBuild: Int = 0

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return isDarkThemeActive ? .lightContent : .darkContent
    }

    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.94, green: 0.96, blue: 1.0, alpha: 1.0)

        setupWebView()
        setupProgressBar()
        setupOfflineOverlay()
        loadHome()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )

        checkForAppUpdate()
    }

    deinit {
        progressObservation?.invalidate()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "pandaApp")
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Setup Native Fullscreen WKWebView (Persistent Login + Pull-to-Refresh + Live Theme Bridge)
    private func setupWebView() {
        let contentController = WKUserContentController()
        contentController.add(self, name: "pandaApp")

        // Mark app environment cleanly so web pages know they are inside Panda iOS App
        let appScript = WKUserScript(
            source: "window.IS_PANDA_IOS_APP = true;",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        contentController.addUserScript(appScript)

        let config = WKWebViewConfiguration()
        // Persistent default WebsiteDataStore -> keeps login session cookies & localStorage across restarts!
        config.websiteDataStore = WKWebsiteDataStore.default()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bounces = true
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 PandaApp/1.0"

        // Native Pull-to-Refresh
        refreshControl.tintColor = UIColor(red: 0.11, green: 0.31, blue: 0.85, alpha: 1.0)
        refreshControl.attributedTitle = NSAttributedString(
            string: "Đang tải lại Panda...",
            attributes: [.font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: UIColor.secondaryLabel]
        )
        refreshControl.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
            guard let self = self, let val = change.newValue else { return }
            let progress = Float(val)
            self.progressBar.isHidden = progress >= 1.0
            self.progressBar.setProgress(progress, animated: true)
        }
    }

    private func setupProgressBar() {
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.progressTintColor = UIColor(red: 0.15, green: 0.39, blue: 0.92, alpha: 1.0)
        progressBar.trackTintColor = .clear
        progressBar.isHidden = true
        view.addSubview(progressBar)

        NSLayoutConstraint.activate([
            progressBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2.5)
        ])
    }

    private func setupOfflineOverlay() {
        offlineOverlay.translatesAutoresizingMaskIntoConstraints = false
        offlineOverlay.backgroundColor = UIColor.systemBackground
        offlineOverlay.isHidden = true

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        let iconLabel = UILabel()
        iconLabel.text = "🐼"
        iconLabel.font = .systemFont(ofSize: 56)

        let titleLabel = UILabel()
        titleLabel.text = "Không có kết nối mạng"
        titleLabel.font = .systemFont(ofSize: 19, weight: .bold)
        titleLabel.textColor = .label

        let descLabel = UILabel()
        descLabel.text = "Vui lòng kiểm tra Wi-Fi / 4G rồi bấm thử lại để kết nối tới Panda."
        descLabel.font = .systemFont(ofSize: 14)
        descLabel.textColor = .secondaryLabel
        descLabel.numberOfLines = 0
        descLabel.textAlignment = .center

        let retryBtn = UIButton(type: .system)
        retryBtn.setTitle("Thử kết nối lại", for: .normal)
        retryBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        retryBtn.backgroundColor = UIColor(red: 0.11, green: 0.31, blue: 0.85, alpha: 1.0)
        retryBtn.setTitleColor(.white, for: .normal)
        retryBtn.layer.cornerRadius = 14
        retryBtn.contentEdgeInsets = UIEdgeInsets(top: 12, left: 26, bottom: 12, right: 26)
        retryBtn.addTarget(self, action: #selector(handleRetryTap), for: .touchUpInside)

        stack.addArrangedSubview(iconLabel)
        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(descLabel)
        stack.addArrangedSubview(retryBtn)

        offlineOverlay.addSubview(stack)
        view.addSubview(offlineOverlay)

        NSLayoutConstraint.activate([
            offlineOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            offlineOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            offlineOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            offlineOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: offlineOverlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: offlineOverlay.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: offlineOverlay.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: offlineOverlay.trailingAnchor, constant: -28)
        ])
    }

    // MARK: - Actions
    private func loadHome() {
        guard let url = URL(string: baseURLString) else { return }
        var req = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30)
        req.httpShouldHandleCookies = true
        webView.load(req)
    }

    @objc private func handlePullToRefresh() {
        if webView.url != nil {
            webView.reload()
        } else {
            loadHome()
        }
    }

    @objc private func handleRetryTap() {
        offlineOverlay.isHidden = true
        handlePullToRefresh()
    }

    @objc private func handleAppWillEnterForeground() {
        checkForAppUpdate()
        // Immediately trigger live UI sync inside the loaded webview when waking app
        webView.evaluateJavaScript("if (typeof window.triggerLiveUiPollNow === 'function') window.triggerLiveUiPollNow();", completionHandler: nil)
    }

    // MARK: - Native Auto-Update Checker (Reads /ajax/live_ui.php?action=app_manifest)
    private func checkForAppUpdate() {
        guard let url = URL(string: manifestEndpoint) else { return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.httpMethod = "GET"

        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ok = json["ok"] as? Bool, ok == true else { return }

            let remoteBuild = json["build"] as? Int ?? 1
            let remoteVersion = json["version"] as? String ?? "1.0.0"
            let downloadUrlStr = (json["download_url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let changelog = (json["changelog"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let forceUpdate = json["force_update"] as? Bool ?? false

            let localBuildStr = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
            let localBuild = Int(localBuildStr) ?? 1

            guard remoteBuild > localBuild,
                  !downloadUrlStr.isEmpty,
                  let dlUrl = URL(string: downloadUrlStr),
                  remoteBuild != self.hasPromptedUpdateBuild else { return }

            self.hasPromptedUpdateBuild = remoteBuild

            DispatchQueue.main.async {
                let msg = changelog.isEmpty
                    ? "Đã có phiên bản Panda v\(remoteVersion) (Build #\(remoteBuild)). Vui lòng cập nhật để nhận tính năng mới nhất."
                    : "Phiên bản mới v\(remoteVersion):\n\(changelog)"

                let alert = UIAlertController(title: "🐼 Có Bản Cập Nhật Mới", message: msg, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Cập nhật ngay", style: .default) { _ in
                    UIApplication.shared.open(dlUrl, options: [:], completionHandler: nil)
                })
                if !forceUpdate {
                    alert.addAction(UIAlertAction(title: "Để sau", style: .cancel, handler: nil))
                }
                self.present(alert, animated: true)
            }
        }.resume()
    }

    // MARK: - Real-Time Live Theme Sync Bridge from Website JS
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "pandaApp",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String,
              type == "live_ui_updated" else { return }

        let theme = body["theme"] as? String ?? "light_glass"
        let isDark = body["isDark"] as? Bool ?? false

        DispatchQueue.main.async {
            self.isDarkThemeActive = isDark
            UIView.animate(withDuration: 0.35) {
                switch theme {
                case "dark_obsidian":
                    self.view.backgroundColor = UIColor(red: 0.043, green: 0.067, blue: 0.125, alpha: 1.0)
                case "cyber_neon":
                    self.view.backgroundColor = UIColor(red: 0.035, green: 0.027, blue: 0.102, alpha: 1.0)
                case "royal_gold":
                    self.view.backgroundColor = UIColor(red: 0.071, green: 0.059, blue: 0.043, alpha: 1.0)
                case "emerald_panda":
                    self.view.backgroundColor = UIColor(red: 0.925, green: 0.992, blue: 0.961, alpha: 1.0)
                case "sakura_pink":
                    self.view.backgroundColor = UIColor(red: 1.0, green: 0.945, blue: 0.949, alpha: 1.0)
                default:
                    self.view.backgroundColor = UIColor(red: 0.94, green: 0.96, blue: 1.0, alpha: 1.0)
                }
                self.setNeedsStatusBarAppearanceUpdate()
            }
            let feedback = UIImpactFeedbackGenerator(style: .light)
            feedback.impactOccurred()
        }
    }

    // MARK: - WKNavigationDelegate
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        offlineOverlay.isHidden = true
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        refreshControl.endRefreshing()
        if (error as NSError).code != NSURLErrorCancelled {
            offlineOverlay.isHidden = false
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        refreshControl.endRefreshing()
        if (error as NSError).code != NSURLErrorCancelled {
            offlineOverlay.isHidden = false
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = (url.scheme ?? "").lowercased()
        // Open Telegram, Zalo, Messenger, Bank apps, Phone, Email natively
        if scheme != "http" && scheme != "https" && scheme != "about" {
            if UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            decisionHandler(.cancel)
            return
        }

        let host = (url.host ?? "").lowercased()
        let isInternal = allowedInternalHosts.contains(host) || host.hasSuffix(".pandadev.site")

        if !isInternal && navigationAction.navigationType == .linkActivated {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }

    // MARK: - WKUIDelegate (Support target="_blank", JS alert, confirm, prompt)
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            let host = (url.host ?? "").lowercased()
            if allowedInternalHosts.contains(host) || host.hasSuffix(".pandadev.site") {
                webView.load(navigationAction.request)
            } else {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: "Panda", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: "Xác nhận", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "Đồng ý", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = UIAlertController(title: "Panda", message: prompt, preferredStyle: .alert)
        alert.addTextField { tf in tf.text = defaultText }
        alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "Xác nhận", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        present(alert, animated: true)
    }
}
