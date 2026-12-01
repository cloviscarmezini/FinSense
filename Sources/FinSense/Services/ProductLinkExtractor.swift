import Foundation

// MARK: - Resultado Estruturado de Extração de Link de Produto

public enum ProductExtractionSource: String, Codable, Hashable, Sendable {
    case jsonLD = "json_ld"
    case openGraph = "open_graph"
    case regexFallback = "regex_fallback"
    case partialNoPrice = "partial_no_price"
    case blocked = "blocked"
}

public struct ProductLinkExtractionResult: Codable, Hashable, Sendable {
    public let url: URL
    public let domain: String
    public let title: String?
    public let priceBRL: Decimal?
    public let source: ProductExtractionSource
    public let blockedReason: String?

    public var hasCompleteData: Bool {
        if let title, !title.isEmpty, let priceBRL, priceBRL > .zero {
            return true
        }
        return false
    }

    public init(
        url: URL,
        domain: String,
        title: String?,
        priceBRL: Decimal?,
        source: ProductExtractionSource,
        blockedReason: String? = nil
    ) {
        self.url = url
        self.domain = domain
        self.title = title
        self.priceBRL = priceBRL
        self.source = source
        self.blockedReason = blockedReason
    }
}

// MARK: - Extrator Assíncrono e Resiliente de Links de Produto

public enum ProductLinkExtractor {

    private static let browserUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"

    /// Detecta o primeiro link HTTP/HTTPS presente em uma mensagem do usuário.
    public static func extractFirstURL(from text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in detector.matches(in: text, options: [], range: nsRange) {
            if let url = match.url,
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                return url
            }
        }
        return nil
    }

    /// Busca o HTML do link com timeout curto (~6s) e extrai título e preço em BRL (`Decimal`).
    /// Em caso de bloqueio HTTP/CAPTCHA ou falha de rede, retorna resultado parcial sem tentar contornar bloqueios.
    public static func fetchAndExtract(
        from url: URL,
        session: URLSession? = nil,
        timeoutSeconds: TimeInterval = 6.0
    ) async -> ProductLinkExtractionResult {
        let domain = cleanDomain(from: url)
        let slugTitle = inferTitleFromURLSlug(url)

        let urlSession: URLSession = {
            if let session { return session }
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = timeoutSeconds
            cfg.timeoutIntervalForResource = timeoutSeconds + 2.0
            cfg.httpCookieAcceptPolicy = .never
            return URLSession(configuration: cfg)
        }()

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeoutSeconds
        req.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("pt-BR,pt;q=0.9,en-US;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")

        do {
            let (data, response) = try await urlSession.data(for: req)
            guard let httpRes = response as? HTTPURLResponse else {
                return ProductLinkExtractionResult(
                    url: url,
                    domain: domain,
                    title: slugTitle,
                    priceBRL: nil,
                    source: .blocked,
                    blockedReason: "Resposta inválida do servidor."
                )
            }

            if httpRes.statusCode == 401 || httpRes.statusCode == 403 || httpRes.statusCode == 429 || httpRes.statusCode == 503 {
                return ProductLinkExtractionResult(
                    url: url,
                    domain: domain,
                    title: slugTitle,
                    priceBRL: nil,
                    source: .blocked,
                    blockedReason: "Acesso bloqueado pelo site (HTTP \(httpRes.statusCode))."
                )
            }

            guard (200...299).contains(httpRes.statusCode) else {
                return ProductLinkExtractionResult(
                    url: url,
                    domain: domain,
                    title: slugTitle,
                    priceBRL: nil,
                    source: .blocked,
                    blockedReason: "Site retornou status HTTP \(httpRes.statusCode)."
                )
            }

            let html = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
                ?? ""

            return parseHTML(html, url: url)
        } catch {
            return ProductLinkExtractionResult(
                url: url,
                domain: domain,
                title: slugTitle,
                priceBRL: nil,
                source: .blocked,
                blockedReason: "Não foi possível carregar a página dentro do tempo limite."
            )
        }
    }

    /// Analisa HTML bruto de forma determinística (testável offline sem rede).
    public static func parseHTML(_ html: String, url: URL) -> ProductLinkExtractionResult {
        let domain = cleanDomain(from: url)
        let slugTitle = inferTitleFromURLSlug(url)

        guard !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ProductLinkExtractionResult(
                url: url,
                domain: domain,
                title: slugTitle,
                priceBRL: nil,
                source: .partialNoPrice,
                blockedReason: "Página vazia retornada pelo servidor."
            )
        }

        if looksLikeAntiBotChallenge(html) {
            return ProductLinkExtractionResult(
                url: url,
                domain: domain,
                title: slugTitle,
                priceBRL: nil,
                source: .blocked,
                blockedReason: "O site solicitou verificação anti-bot (CAPTCHA)."
            )
        }

        // 1. Prioridade Máxima: JSON-LD (@type: Product + offers.price)
        let jsonLD = extractFromJSONLD(html)
        if let price = jsonLD.price, price > .zero {
            let resolvedTitle = cleanProductTitle(jsonLD.title)
                ?? extractMetaTitle(from: html)
                ?? slugTitle
            return ProductLinkExtractionResult(
                url: url,
                domain: domain,
                title: resolvedTitle,
                priceBRL: price,
                source: .jsonLD,
                blockedReason: nil
            )
        }

        // 2. Meta tags OpenGraph / Product / Schema Microdata
        let ogTitle = cleanProductTitle(jsonLD.title) ?? extractMetaTitle(from: html)
        if let ogPrice = extractMetaPrice(from: html), ogPrice > .zero {
            return ProductLinkExtractionResult(
                url: url,
                domain: domain,
                title: ogTitle ?? slugTitle,
                priceBRL: ogPrice,
                source: .openGraph,
                blockedReason: nil
            )
        }

        // 3. Fallback Seguro via Regex em R$
        if let regexPrice = extractSafeBRLRegexPrice(from: html), regexPrice > .zero {
            return ProductLinkExtractionResult(
                url: url,
                domain: domain,
                title: ogTitle ?? slugTitle,
                priceBRL: regexPrice,
                source: .regexFallback,
                blockedReason: nil
            )
        }

        // 4. Resultado Parcial Gracioso (sem preço)
        return ProductLinkExtractionResult(
            url: url,
            domain: domain,
            title: ogTitle ?? slugTitle,
            priceBRL: nil,
            source: .partialNoPrice,
            blockedReason: "Preço não encontrado de forma confiável no HTML da página."
        )
    }

    // MARK: - 1. Extração JSON-LD

    private static func extractFromJSONLD(_ html: String) -> (title: String?, price: Decimal?) {
        let pattern = #"<script[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return (nil, nil)
        }

        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        var bestTitle: String? = nil

        for match in regex.matches(in: html, options: [], range: nsRange) {
            guard match.numberOfRanges > 1,
                  let scriptRange = Range(match.range(at: 1), in: html) else { continue }
            let rawJSON = String(html[scriptRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = rawJSON.data(using: .utf8),
                  let jsonObj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
                continue
            }

            let found = findProductInJSONLDNode(jsonObj)
            if bestTitle == nil, let t = found.title {
                bestTitle = t
            }
            if let p = found.price, p > .zero {
                return (found.title ?? bestTitle, p)
            }
        }

        return (bestTitle, nil)
    }

    private static func findProductInJSONLDNode(_ node: Any) -> (title: String?, price: Decimal?) {
        if let array = node as? [Any] {
            var fallbackTitle: String? = nil
            for element in array {
                let res = findProductInJSONLDNode(element)
                if fallbackTitle == nil { fallbackTitle = res.title }
                if let p = res.price, p > .zero {
                    return (res.title ?? fallbackTitle, p)
                }
            }
            return (fallbackTitle, nil)
        }

        guard let dict = node as? [String: Any] else {
            return (nil, nil)
        }

        if let graph = dict["@graph"] {
            let graphRes = findProductInJSONLDNode(graph)
            if graphRes.price != nil || graphRes.title != nil {
                return graphRes
            }
        }

        let isProduct: Bool = {
            if let typeStr = dict["@type"] as? String {
                return typeStr.localizedCaseInsensitiveContains("Product")
            }
            if let typeArr = dict["@type"] as? [Any] {
                return typeArr.compactMap { $0 as? String }.contains { $0.localizedCaseInsensitiveContains("Product") }
            }
            return false
        }()

        guard isProduct else {
            return (nil, nil)
        }

        let rawTitle = (dict["name"] as? String).map(decodeHTMLEntities)
        var extractedPrice: Decimal? = nil

        if let offers = dict["offers"] {
            extractedPrice = extractPriceFromOffersNode(offers)
        }
        if extractedPrice == nil {
            extractedPrice = parseFlexibleDecimal(dict["price"])
        }

        return (rawTitle, extractedPrice)
    }

    private static func extractPriceFromOffersNode(_ offers: Any) -> Decimal? {
        if let arr = offers as? [Any] {
            for item in arr {
                if let p = extractPriceFromOffersNode(item), p > .zero {
                    return p
                }
            }
            return nil
        }
        guard let dict = offers as? [String: Any] else { return nil }

        for key in ["price", "lowPrice", "highPrice"] {
            if let dec = parseFlexibleDecimal(dict[key]), dec > .zero {
                return dec
            }
        }
        if let nested = dict["offers"] {
            return extractPriceFromOffersNode(nested)
        }
        if let spec = dict["priceSpecification"] {
            return extractPriceFromOffersNode(spec)
        }
        return nil
    }

    // MARK: - 2. Meta Tags OpenGraph / Twitter / Microdata

    private static func extractMetaTitle(from html: String) -> String? {
        let metaKeys = ["og:title", "twitter:title"]
        for key in metaKeys {
            if let content = extractMetaContent(from: html, key: key),
               let cleaned = cleanProductTitle(content) {
                return cleaned
            }
        }

        let titlePattern = #"<title[^>]*>([\s\S]*?)</title>"#
        if let regex = try? NSRegularExpression(pattern: titlePattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: html, options: [], range: NSRange(html.startIndex..<html.endIndex, in: html)),
           match.numberOfRanges > 1,
           let range = Range(match.range(at: 1), in: html) {
            return cleanProductTitle(String(html[range]))
        }

        return nil
    }

    private static func extractMetaPrice(from html: String) -> Decimal? {
        let priceKeys = [
            "product:price:amount",
            "og:price:amount",
            "product:sale_price:amount",
            "price"
        ]
        for key in priceKeys {
            if let raw = extractMetaContent(from: html, key: key),
               let dec = parseFlexibleDecimal(raw),
               dec > .zero {
                return dec
            }
        }

        if let twitterData1 = extractMetaContent(from: html, key: "twitter:data1"),
           twitterData1.contains("R$"),
           let dec = extractSafeBRLRegexPrice(from: twitterData1) {
            return dec
        }

        return nil
    }

    private static func extractMetaContent(from html: String, key: String) -> String? {
        let escapedKey = NSRegularExpression.escapedPattern(for: key)
        let patterns = [
            #"<meta[^>]+(?:property|name|itemprop)\s*=\s*["']\#(escapedKey)["'][^>]+content\s*=\s*["']([^"']+)["']"#,
            #"<meta[^>]+content\s*=\s*["']([^"']+)["'][^>]+(?:property|name|itemprop)\s*=\s*["']\#(escapedKey)["']"#
        ]
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: html, options: [], range: nsRange),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: html) {
                return decodeHTMLEntities(String(html[range]))
            }
        }
        return nil
    }

    // MARK: - 3. Fallback Seguro via Regex em R$

    private static func extractSafeBRLRegexPrice(from html: String) -> Decimal? {
        // Remove scripts e styles para evitar capturar literais irrelevantes de JavaScript
        var stripped = html
        for blockPattern in [#"<script[\s\S]*?</script>"#, #"<style[\s\S]*?</style>"#] {
            if let rx = try? NSRegularExpression(pattern: blockPattern, options: [.caseInsensitive]) {
                stripped = rx.stringByReplacingMatches(
                    in: stripped,
                    options: [],
                    range: NSRange(stripped.startIndex..<stripped.endIndex, in: stripped),
                    withTemplate: " "
                )
            }
        }

        // Captura padrões brasileiros: R$ 4.999,00 | R$ 299,90 | R$ 1200
        let pattern = #"R\$\s*((?:\d{1,3}(?:\.\d{3})+|\d+)(?:,\d{2})?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }

        let nsRange = NSRange(stripped.startIndex..<stripped.endIndex, in: stripped)
        var nonInstallmentCandidates: [Decimal] = []
        var allCandidates: [Decimal] = []

        for match in regex.matches(in: stripped, options: [], range: nsRange) {
            guard match.numberOfRanges > 1,
                  let numRange = Range(match.range(at: 1), in: stripped),
                  let fullRange = Range(match.range(at: 0), in: stripped) else { continue }

            let rawNum = String(stripped[numRange])
            guard let dec = parseBrazilianCurrencyNumber(rawNum), dec > Decimal(1) else { continue }
            allCandidates.append(dec)

            // Verifica janela imediatamente anterior para ignorar "10x de R$ ..." ou "frete R$ ..."
            let prefixStart = stripped.index(fullRange.lowerBound, offsetBy: -24, limitedBy: stripped.startIndex) ?? stripped.startIndex
            let contextBefore = stripped[prefixStart..<fullRange.lowerBound].lowercased()
            let isInstallmentOrShipping = contextBefore.contains("x de") || contextBefore.contains("x ") || contextBefore.contains("frete") || contextBefore.contains("economize")
            if !isInstallmentOrShipping {
                nonInstallmentCandidates.append(dec)
            }
        }

        return nonInstallmentCandidates.first ?? allCandidates.first
    }

    // MARK: - Helpers de Limpeza, Anti-Bot e Parsing Numérico

    private static func looksLikeAntiBotChallenge(_ html: String) -> Bool {
        // Se já existe JSON-LD de produto válido na página, não é página de bloqueio
        if html.localizedCaseInsensitiveContains("application/ld+json") && html.localizedCaseInsensitiveContains("\"@type\"") {
            return false
        }
        let lower = html.lowercased()
        let challengeMarkers = [
            "validatecaptcha",
            "opfcaptcha",
            "digite os caracteres que você vê",
            "enter the characters you see below",
            "cf-chl-bypass",
            "challenge-platform",
            "verifique se você é humano",
            "verify you are human"
        ]
        return challengeMarkers.contains { lower.contains($0) }
    }

    private static func roundCents(_ value: Decimal) -> Decimal {
        var input = value
        var output = Decimal.zero
        NSDecimalRound(&output, &input, 2, .plain)
        return output
    }

    private static func toDecimal(_ value: Double) -> Decimal {
        guard value.isFinite else { return .zero }
        let cents = Int((value * 100.0).rounded())
        return Decimal(cents) / Decimal(100)
    }

    private static func parseFlexibleDecimal(_ raw: Any?) -> Decimal? {
        if let num = raw as? NSNumber {
            let d = num.doubleValue
            guard d.isFinite, d > 0 else { return nil }
            return toDecimal(d)
        }
        guard let str = raw as? String else { return nil }
        let trimmed = str
            .replacingOccurrences(of: "R$", with: "")
            .replacingOccurrences(of: "BRL", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Se contém vírgula como separador decimal brasileiro (ex: "4.999,90" ou "299,90")
        if trimmed.contains(",") {
            let lastComma = trimmed.lastIndex(of: ",")!
            let lastDot = trimmed.lastIndex(of: ".")
            if lastDot == nil || lastComma > lastDot! {
                return parseBrazilianCurrencyNumber(trimmed)
            } else {
                // Formato americano com milhar vírgula: "4,999.90"
                let cleanUS = trimmed.replacingOccurrences(of: ",", with: "")
                if let dec = Decimal(string: cleanUS), dec > .zero {
                    return roundCents(dec)
                }
            }
        }

        if let dec = Decimal(string: trimmed), dec > .zero {
            return roundCents(dec)
        }
        return nil
    }

    private static func parseBrazilianCurrencyNumber(_ raw: String) -> Decimal? {
        let normalized = raw
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let dec = Decimal(string: normalized), dec > .zero else { return nil }
        return roundCents(dec)
    }

    private static func cleanProductTitle(_ title: String?) -> String? {
        guard var t = title else { return nil }
        t = decodeHTMLEntities(t)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        while t.contains("  ") {
            t = t.replacingOccurrences(of: "  ", with: " ")
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)

        let suffixes = [
            " | Amazon.com.br", " : Amazon.com.br", " - Amazon.com.br",
            " | Mercado Livre", " - Mercado Livre",
            " | KaBuM!", " - KaBuM!",
            " | Magazine Luiza", " - Magazine Luiza",
            " | Casas Bahia", " | Shopee Brasil"
        ]
        for suffix in suffixes {
            if let range = t.range(of: suffix, options: [.caseInsensitive, .backwards]) {
                t = String(t[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        guard t.count >= 2 else { return nil }
        return t.count > 110 ? String(t.prefix(110)).trimmingCharacters(in: .whitespacesAndNewlines) : t
    }

    private static func decodeHTMLEntities(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    public static func cleanDomain(from url: URL) -> String {
        guard var host = url.host?.lowercased() else { return url.absoluteString }
        if host.hasPrefix("www.") {
            host.removeFirst(4)
        }
        return host
    }

    private static func inferTitleFromURLSlug(_ url: URL) -> String? {
        let ignoredSegments: Set<String> = ["dp", "gp", "product", "produtos", "produto", "p", "item", "br"]
        let candidates = url.pathComponents
            .filter { $0 != "/" && !ignoredSegments.contains($0.lowercased()) }
            .filter { seg in
                let hasLetters = seg.rangeOfCharacter(from: .letters) != nil
                let hyphenCount = seg.filter { $0 == "-" }.count
                return hasLetters && (hyphenCount >= 2 || seg.count >= 12)
            }

        guard let bestSeg = candidates.max(by: { $0.count < $1.count }) else {
            return nil
        }

        var cleaned = bestSeg.removingPercentEncoding ?? bestSeg
        // Remove prefixos tipo MLB-123456789-
        if let rx = try? NSRegularExpression(pattern: #"^ml[a-z]-?\d+-?"#, options: [.caseInsensitive]) {
            cleaned = rx.stringByReplacingMatches(
                in: cleaned,
                options: [],
                range: NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned),
                withTemplate: ""
            )
        }
        cleaned = cleaned
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: ".html", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard cleaned.count >= 4 else { return nil }
        return cleaned.capitalized
    }
}
