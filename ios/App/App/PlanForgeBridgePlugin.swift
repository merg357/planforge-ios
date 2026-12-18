import Foundation
import UIKit
import WebKit
import Capacitor
import StoreKit

/// PlanForgeBridgePlugin — iOS counterpart of the Android shell's native
/// surface for PlanForge Emergency Plan Cards: `AndroidBridge`
/// (setSubScreen, openStore, getInstallInfo), `ReviewBridge` (Play
/// In-App Review -> SKStoreReviewController) and `ForgeBridge`
/// (savePng / sharePng / savePdf / printPng exports). A document-start
/// user script defines these objects with the exact JS-facing
/// names/signatures the shipped web core calls. PlanForge is a $0.99
/// PAID-UPFRONT app with NO in-app purchases: this plugin ships NO
/// StoreKit purchase code — there is nothing to buy, restore or unlock.
/// Exports are written to a temporary file and handed to the system
/// share/save sheet or the print panel; nothing is uploaded anywhere,
/// matching the Android app's no-network construction.
@objc(PlanForgeBridgePlugin)
public class PlanForgeBridgePlugin: CAPPlugin, CAPBridgedPlugin {

    public let identifier = "PlanForgeBridgePlugin"
    public let jsName = "PlanForgeBridge"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "openStore", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "reviewRequest", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "forgeFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "forgePrint", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openUrl", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "forgePdfExact", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "forgePdfMulti", returnType: CAPPluginReturnPromise)
    ]

    private static let shimJS = #"""
(function(){
  if (window.AndroidBridge) return;
  function plugin(){ return window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.PlanForgeBridge; }
  function callNative(name, opts){ var p = plugin(); if (p && p[name]) { try { var r = p[name](opts || {}); if (r && r.catch) r.catch(function(){}); } catch(e){} } }
  var fiKey = 'planforge_ios_first_install';
  var fi = 0;
  try { fi = parseInt(localStorage.getItem(fiKey) || '0', 10) || 0; if (!fi) { fi = Date.now(); localStorage.setItem(fiKey, String(fi)); } } catch(e){ fi = Date.now(); }
  window.__cfInstallInfo = JSON.stringify({firstInstallTime: fi, lastUpdateTime: fi});
  window.AndroidBridge = {
    setSubScreen: function(sub){ window.__cfSubScreen = sub; },
    openStore: function(pkg){ callNative('openStore', {pkg: pkg || ''}); },
    openUrl: function(url){ callNative('openUrl', {url: url || ''}); },
    getInstallInfo: function(){ return window.__cfInstallInfo; }
  };
  window.Android = window.AndroidBridge;
  window.ReviewBridge = {
    requestReview: function(){ callNative('reviewRequest', {}); }
  };
  window.ForgeBridge = {
    savePng: function(b64, name){ callNative('forgeFile', {b64: b64 || '', name: name || 'planforge.png', mode: 'save'}); },
    sharePng: function(b64, name, text){ callNative('forgeFile', {b64: b64 || '', name: name || 'planforge.png', mode: 'share', text: text || ''}); },
    savePdf: function(b64, name){ callNative('forgeFile', {b64: b64 || '', name: name || 'planforge-sheet.pdf', mode: 'save'}); },
    printPng: function(b64, job){ callNative('forgePrint', {b64: b64 || '', job: job || 'PlanForge print sheet'}); },
    savePdfExact: function(b64, name, wIn, hIn){ callNative('forgePdfExact', {b64: b64 || '', name: name || 'planforge-sheet.pdf', wIn: wIn || 8.5, hIn: hIn || 11}); },
    savePdfMulti: function(pagesJson, name, wIn, hIn){ callNative('forgePdfMulti', {pages: pagesJson || '[]', name: name || 'planforge-batch.pdf', wIn: wIn || 8.5, hIn: hIn || 11}); }
  };
})();
"""#

    override public func load() {
        if let webView = bridge?.webView {
            webView.configuration.userContentController.addUserScript(
                WKUserScript(source: PlanForgeBridgePlugin.shimJS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func appDidBecomeActive() {
        eval("window.__onNativeResume&&window.__onNativeResume()")
    }

    private func eval(_ js: String) {
        DispatchQueue.main.async { [weak self] in
            self?.bridge?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func forgeResult(_ action: String, _ ok: Bool) {
        eval("window.__onForgeResult&&window.__onForgeResult('\(action)',\(ok))")
    }

    // MARK: - AndroidBridge.openStore

    @objc func openStore(_ call: CAPPluginCall) {
        let pkg = call.getString("pkg") ?? ""
        DispatchQueue.main.async {
            if pkg == Bundle.main.bundleIdentifier {
                if let scene = self.bridge?.viewController?.view.window?.windowScene {
                    SKStoreReviewController.requestReview(in: scene)
                }
            } else if !pkg.isEmpty {
                let term = pkg.split(separator: ".").last.map(String.init) ?? pkg
                if let url = URL(string: "https://apps.apple.com/search?term=\(term)") {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            }
        }
        call.resolve()
    }

    // MARK: - ReviewBridge (gated in-app review prompt)

    @objc func reviewRequest(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            if let scene = self?.bridge?.viewController?.view.window?.windowScene {
                SKStoreReviewController.requestReview(in: scene)
            }
            self?.eval("window.__onReviewResult&&window.__onReviewResult(true)")
        }
        call.resolve()
    }

    // MARK: - ForgeBridge exports (save / share / pdf)

    @objc func forgeFile(_ call: CAPPluginCall) {
        let b64 = call.getString("b64") ?? ""
        let rawName = call.getString("name") ?? "planforge.png"
        let name = rawName.replacingOccurrences(of: "/", with: "_")
        let isPdf = name.lowercased().hasSuffix(".pdf")
        let action = isPdf ? "pdf" : "save"
        guard let data = Data(base64Encoded: b64), !data.isEmpty else {
            forgeResult(action, false)
            call.resolve()
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try data.write(to: url, options: .atomic) } catch {
            forgeResult(action, false)
            call.resolve()
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let vc = self?.bridge?.viewController else { self?.forgeResult(action, false); return }
            let avc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            avc.popoverPresentationController?.sourceView = vc.view
            avc.completionWithItemsHandler = { _, completed, _, _ in
                self?.forgeResult(action, completed)
            }
            vc.present(avc, animated: true, completion: nil)
        }
        call.resolve()
    }

    // MARK: - ForgeBridge print

    @objc func forgePrint(_ call: CAPPluginCall) {
        let b64 = call.getString("b64") ?? ""
        let job = call.getString("job") ?? "PlanForge print sheet"
        guard let data = Data(base64Encoded: b64), let img = UIImage(data: data) else {
            forgeResult("print", false)
            call.resolve()
            return
        }
        DispatchQueue.main.async { [weak self] in
            let pc = UIPrintInteractionController.shared
            let info = UIPrintInfo(dictionary: nil)
            info.outputType = .photo
            info.jobName = job
            pc.printInfo = info
            pc.printingItem = img
            pc.present(animated: true) { _, completed, _ in
                self?.forgeResult("print", completed)
            }
        }
        call.resolve()
    }

    // MARK: - AndroidBridge.openUrl (browser hand-off)

    @objc func openUrl(_ call: CAPPluginCall) {
        let raw = call.getString("url") ?? ""
        DispatchQueue.main.async {
            if let url = URL(string: raw) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
        call.resolve()
    }

    // MARK: - ForgeBridge exact-size / multi-page PDF

    private func pdfURL(_ rawName: String, _ fallback: String) -> URL {
        let name = (rawName.isEmpty ? fallback : rawName).replacingOccurrences(of: "/", with: "_")
        return FileManager.default.temporaryDirectory.appendingPathComponent(name)
    }

    private func presentFile(_ url: URL, _ action: String) {
        DispatchQueue.main.async { [weak self] in
            guard let vc = self?.bridge?.viewController else { self?.forgeResult(action, false); return }
            let avc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            avc.popoverPresentationController?.sourceView = vc.view
            avc.completionWithItemsHandler = { _, completed, _, _ in
                self?.forgeResult(action, completed)
            }
            vc.present(avc, animated: true, completion: nil)
        }
    }

    @objc func forgePdfExact(_ call: CAPPluginCall) {
        let b64 = call.getString("b64") ?? ""
        let name = call.getString("name") ?? "planforge-sheet.pdf"
        let wIn = call.getDouble("wIn") ?? 8.5
        let hIn = call.getDouble("hIn") ?? 11.0
        guard let data = Data(base64Encoded: b64), let img = UIImage(data: data) else {
            forgeResult("pdf", false); call.resolve(); return
        }
        let rect = CGRect(x: 0, y: 0, width: wIn * 72.0, height: hIn * 72.0)
        let renderer = UIGraphicsPDFRenderer(bounds: rect)
        let url = pdfURL(name, "planforge-sheet.pdf")
        do {
            try renderer.writePDF(to: url) { ctx in
                ctx.beginPage()
                img.draw(in: rect)
            }
            presentFile(url, "pdf")
        } catch { forgeResult("pdf", false) }
        call.resolve()
    }

    @objc func forgePdfMulti(_ call: CAPPluginCall) {
        let pagesJson = call.getString("pages") ?? "[]"
        let name = call.getString("name") ?? "planforge-batch.pdf"
        let wIn = call.getDouble("wIn") ?? 8.5
        let hIn = call.getDouble("hIn") ?? 11.0
        var images: [UIImage] = []
        if let jd = pagesJson.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: jd) as? [String] {
            for p in arr {
                if let d = Data(base64Encoded: p), let im = UIImage(data: d) { images.append(im) }
            }
        }
        guard !images.isEmpty else { forgeResult("pdf", false); call.resolve(); return }
        let rect = CGRect(x: 0, y: 0, width: wIn * 72.0, height: hIn * 72.0)
        let renderer = UIGraphicsPDFRenderer(bounds: rect)
        let url = pdfURL(name, "planforge-batch.pdf")
        do {
            try renderer.writePDF(to: url) { ctx in
                for im in images {
                    ctx.beginPage()
                    im.draw(in: rect)
                }
            }
            presentFile(url, "pdf")
        } catch { forgeResult("pdf", false) }
        call.resolve()
    }
}
