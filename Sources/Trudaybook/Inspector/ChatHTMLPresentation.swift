import Foundation
import TrudaybookCore

/// В чате WebKit показывает разметку и встроенные картинки. Внешние картинки
/// по-прежнему проходят через загрузчик мессенджера и его разрешение.
struct ChatHTMLPresentation: Equatable {
    let formatting: ConversationMessage.Formatting
    let signatures: ChatSignatureMode

    // Политика стоит перед разметкой письма. Само письмо может лишь её ужесточить.
    static let head = """
        <!doctype html>
        <meta http-equiv="Content-Security-Policy"
              content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
        <meta http-equiv="x-dns-prefetch-control" content="off">
        """

    static let style = """
        <style>
        html { font: 14px -apple-system, sans-serif; min-height: 0 !important; height: auto !important; }
        body { display: flow-root !important;
               margin: 0 !important; padding: 0 !important; min-height: 0 !important; height: auto !important;
               overflow-wrap: anywhere; }
        img { max-width: 100% !important; height: auto !important; }
        td, th { overflow-wrap: anywhere; }
        </style>
        """

    var arguments: [String: Any] {
        ["current": formatting.currentText as Any? ?? NSNull(),
         "beforeSignature": formatting.beforeSignature as Any? ?? NSNull(),
         "signatures": signatures.rawValue]
    }

    /// Используем те же границы, что и у текстовой реплики. Range удаляет
    /// только хвост документа, сохраняя ячейки, абзацы и ссылки до границы.
    /// Если HTML и текст расходятся, Swift покажет обычную реплику.
    static let prepare = #"""
        const body = document.body;
        if (!body) return false;
        for (const element of body.querySelectorAll("script, iframe, object, embed, video, audio, template, noscript")) {
            element.remove();
        }
        for (const element of body.querySelectorAll("[srcset]")) element.removeAttribute("srcset");
        const embedded = new RegExp("^data:image/(?:jpeg|png|gif|webp|bmp|tiff|heic|heif);base64,", "i");
        let imageCount = 0;
        for (const image of body.querySelectorAll("img")) {
            if (!embedded.test(image.getAttribute("src") || "") || ++imageCount > 24) image.remove();
        }
        for (const field of body.querySelectorAll("input, textarea, select, button")) field.disabled = true;

        const ignore = /[\s\u200B\u200E\u200F\uFEFF]/;
        function boundary(prefix) {
            const expected = prefix.replace(/[\s\u200B\u200E\u200F\uFEFF]/g, "");
            const nodes = document.createTreeWalker(body, NodeFilter.SHOW_TEXT, {
                acceptNode: node => node.parentElement.closest("style, [hidden]")
                    ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT
            });
            let matched = 0;
            for (let node = nodes.nextNode(); node; node = nodes.nextNode()) {
                for (let index = 0; index < node.data.length; index++) {
                    if (ignore.test(node.data[index])) continue;
                    if (matched === expected.length) return [node, index];
                    if (node.data[index] !== expected[matched++]) return null;
                }
            }
            return matched === expected.length ? [body, body.childNodes.length] : null;
        }
        function cut(point) {
            const tail = document.createRange();
            tail.setStart(...point);
            tail.setEnd(body, body.childNodes.length);
            tail.deleteContents();
        }
        if (current !== null) {
            const quote = boundary(current);
            if (!quote) return false;
            cut(quote);
        }
        if (beforeSignature !== null && signatures !== "full") {
            const marker = body.querySelector("[data-trudaybook-footer]");
            const point = boundary(beforeSignature);
            let start = marker ? [marker.parentNode, Array.from(marker.parentNode.childNodes).indexOf(marker)] : point;
            if (!start) return false;
            // Эвристика может найти строку подписи раньше размеченного логотипа.
            if (marker && point) {
                const range = document.createRange();
                range.setStart(...start);
                range.collapse(true);
                if (range.comparePoint(...point) < 0) start = point;
            }
            if (signatures === "hidden") {
                cut(start);
            } else {
                const range = document.createRange();
                range.setStart(...start);
                range.setEnd(body, body.childNodes.length);
                for (const image of body.querySelectorAll("img")) {
                    if (range.intersectsNode(image)) image.remove();
                }
            }
        }
        // Стили приложения должны остаться в head после удаления хвоста.
        document.head.insertAdjacentHTML("beforeend", decoration);
        return true;
        """#
}
