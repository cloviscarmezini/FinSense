import Foundation

// MARK: - Modelos de Lançamento e Contexto Conversacional ("Posso Comprar Isso?")

public enum AffordabilityLaunchMode: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case cash = "cash"
    case creditCard = "creditCard"
    case recurring = "recurring"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .cash: return "À Vista (Conta)"
        case .creditCard: return "Cartão de Crédito"
        case .recurring: return "Recorrente Mensal"
        }
    }
}

public struct AffordabilityTransactionDraft: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var itemName: String
    public var amount: Decimal
    public var launchMode: AffordabilityLaunchMode
    public var date: Date
    public var accountId: UUID?
    public var creditCardId: UUID?
    public var installments: Int
    public var categoryId: UUID
    public var productURLString: String
    public var notes: String
    public var isCommitted: Bool
    public var committedTransactionIds: [UUID]?

    public init(
        id: UUID = UUID(),
        itemName: String,
        amount: Decimal,
        launchMode: AffordabilityLaunchMode,
        date: Date,
        accountId: UUID? = nil,
        creditCardId: UUID? = nil,
        installments: Int = 1,
        categoryId: UUID,
        productURLString: String = "",
        notes: String = "",
        isCommitted: Bool = false,
        committedTransactionIds: [UUID]? = nil
    ) {
        self.id = id
        self.itemName = itemName
        self.amount = amount
        self.launchMode = launchMode
        self.date = date
        self.accountId = accountId
        self.creditCardId = creditCardId
        self.installments = max(1, min(24, installments))
        self.categoryId = categoryId
        self.productURLString = productURLString
        self.notes = notes
        self.isCommitted = isCommitted
        self.committedTransactionIds = committedTransactionIds
    }
}

public struct PendingAffordabilityContext: Codable, Hashable, Sendable {
    public var stage: String // "awaiting_price" | "evaluated"
    public var itemName: String?
    public var amount: Decimal?
    public var preferredMethod: AffordabilityPaymentMethod
    public var installments: Int?
    public var targetDate: Date?
    public var categoryId: UUID?
    public var productURLString: String?
    public var domain: String?
    public var blockedReason: String?

    public init(
        stage: String,
        itemName: String? = nil,
        amount: Decimal? = nil,
        preferredMethod: AffordabilityPaymentMethod = .auto,
        installments: Int? = nil,
        targetDate: Date? = nil,
        categoryId: UUID? = nil,
        productURLString: String? = nil,
        domain: String? = nil,
        blockedReason: String? = nil
    ) {
        self.stage = stage
        self.itemName = itemName
        self.amount = amount
        self.preferredMethod = preferredMethod
        self.installments = installments
        self.targetDate = targetDate
        self.categoryId = categoryId
        self.productURLString = productURLString
        self.domain = domain
        self.blockedReason = blockedReason
    }
}

// MARK: - Ferramentas Estruturadas para o AIToolRegistry (Zero Matemática na LLM)

@MainActor
public final class SimulatePurchaseAffordabilityTool: AIToolProtocol {
    public let name = "simulate_purchase_affordability"
    public let description = "Simula deterministicamente a viabilidade de uma compra ('Posso Comprar Isso?') avaliando caixa à vista (Vale Intramês e próxima data segura), cartões de crédito (limites, melhor dia e cascata de parcelas), financiamento (PRICE + DTI) e impacto em orçamentos."

    public var parametersSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "itemName": ["type": "string", "description": "Nome do produto ou bem desejado"],
                "amount": ["type": "number", "description": "Valor total da compra em R$"],
                "preferredMethod": ["type": "string", "enum": ["auto", "cash", "creditCard", "financing"]],
                "installments": ["type": "integer", "description": "Quantidade de parcelas opcional (ex: 1, 3, 6, 12, 48)"],
                "targetDate": ["type": "string", "description": "Data desejada YYYY-MM-DD opcional"],
                "productURL": ["type": "string", "description": "URL do produto opcional"]
            ],
            "required": ["itemName", "amount"]
        ]
    }

    private let store: FinancialDataStore

    public init(store: FinancialDataStore) {
        self.store = store
    }

    public func execute(parameters: [String: Any]) async throws -> [String: Any] {
        let itemName = (parameters["itemName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Compra"
        let rawAmount: Decimal = {
            if let num = parameters["amount"] as? NSNumber {
                return AffordabilityEngine.toDecimal(num.doubleValue)
            }
            if let str = parameters["amount"] as? String, let d = Double(str.replacingOccurrences(of: ",", with: ".")) {
                return AffordabilityEngine.toDecimal(d)
            }
            return .zero
        }()
        let methodRaw = (parameters["preferredMethod"] as? String) ?? "auto"
        let method = AffordabilityPaymentMethod(rawValue: methodRaw) ?? .auto
        let installments = (parameters["installments"] as? NSNumber)?.intValue
        let targetDate: Date = {
            if let ds = parameters["targetDate"] as? String {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.dateFormat = "yyyy-MM-dd"
                if let parsed = df.date(from: ds) { return parsed }
            }
            return store.effectiveCurrentDate
        }()
        let productURL = (parameters["productURL"] as? String).flatMap { URL(string: $0) }

        let query = AffordabilityQuery(
            itemName: itemName.isEmpty ? "Compra" : itemName,
            amount: rawAmount,
            preferredMethod: method,
            installments: installments,
            targetDate: targetDate,
            productURL: productURL
        )
        let report = AffordabilityEngine.evaluate(query: query, store: store)
        return AffordabilityConversationPlanner.reportToDictionary(report)
    }
}

@MainActor
public final class ExtractProductLinkTool: AIToolProtocol {
    public let name = "extract_product_link"
    public let description = "Extrai título e preço em R$ de um link de produto (Amazon, Mercado Livre, Kabum, etc.) via JSON-LD, OpenGraph e fallback resiliente."

    public var parametersSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "url": ["type": "string", "description": "URL completa http/https do produto"]
            ],
            "required": ["url"]
        ]
    }

    public init() {}

    public func execute(parameters: [String: Any]) async throws -> [String: Any] {
        guard let urlStr = parameters["url"] as? String,
              let url = URL(string: urlStr.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return ["error": "URL inválida."]
        }
        let extracted = await ProductLinkExtractor.fetchAndExtract(from: url)
        var dict: [String: Any] = [
            "url": extracted.url.absoluteString,
            "domain": extracted.domain,
            "source": extracted.source.rawValue,
            "hasCompleteData": extracted.hasCompleteData
        ]
        if let title = extracted.title { dict["title"] = title }
        if let price = extracted.priceBRL {
            dict["priceBRL"] = AffordabilityEngine.toDouble(price)
            dict["priceFormatted"] = AffordabilityEngine.formatBRL(price)
        }
        if let blocked = extracted.blockedReason { dict["blockedReason"] = blocked }
        return dict
    }
}

// MARK: - Planejador Conversacional, Slot-Filling e Conversão em Transação

@MainActor
public enum AffordabilityConversationPlanner {

    public static let contextToolName = "affordability_simulation_context"

    public struct ParsedAffordabilityInput: Sendable {
        public var isAffordabilityIntent: Bool
        public var itemName: String?
        public var amount: Decimal?
        public var preferredMethod: AffordabilityPaymentMethod?
        public var installments: Int?
        public var targetDate: Date?
        public var productURL: URL?
        public var matchedCardId: UUID?
        public var matchedAccountId: UUID?
        public var matchedCategoryId: UUID?
        public var isAffirmativeLaunch: Bool
        public var isNegativeCancel: Bool
    }

    // MARK: - Detecção de Intenção e Extração de Slots em Linguagem Natural

    public static func parseUserMessage(
        _ rawPrompt: String,
        store: FinancialDataStore,
        hasActivePendingContext: Bool,
        hasRecentReport: Bool
    ) -> ParsedAffordabilityInput {
        let trimmed = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let norm = normalize(trimmed)

        let explicitModeTag = trimmed.contains("[MODO:POSSO_COMPRAR]")
        let cleanText = trimmed.replacingOccurrences(of: "[MODO:POSSO_COMPRAR]", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let normClean = normalize(cleanText)

        let detectedURL = ProductLinkExtractor.extractFirstURL(from: cleanText)
        let installments = extractInstallments(from: normClean)
        let method = extractPreferredMethod(from: normClean, installments: installments)
        let amount = extractAmountDecimal(from: cleanText, ignoringInstallments: installments)
        let targetDate = extractTargetDate(from: normClean, referenceNow: store.effectiveCurrentDate, calendar: store.calendar)

        let matchedCard = store.creditCards.first { card in
            let cn = normalize(card.name)
            return !cn.isEmpty && normClean.contains(cn)
        }
        let matchedAccount = store.accounts.first { acc in
            let an = normalize(acc.name)
            return !an.isEmpty && normClean.contains(an)
        }
        let matchedCat = store.categories.filter { $0.type == .expense }.first { cat in
            let catNorm = normalize(cat.name)
            return catNorm.count >= 4 && normClean.contains(catNorm)
        }

        let purchaseTriggerPhrases = [
            "posso comprar", "consigo comprar", "da pra comprar", "da para comprar",
            "cabe no orcamento", "cabe no meu orcamento", "cabe no bolso", "cabe no meu bolso",
            "posso fazer uma compra", "posso fazer essa compra", "posso gastar",
            "posso financiar", "consigo financiar", "vale a pena comprar",
            "simular compra", "simulacao de compra", "viabilidade de compra",
            "comprar isso", "comprar esse", "comprar essa", "comprar um ", "comprar uma "
        ]
        let hasDirectTrigger = explicitModeTag || purchaseTriggerPhrases.contains { normClean.contains($0) }
        let hasURLPurchaseIntent = detectedURL != nil && (
            hasDirectTrigger ||
            hasActivePendingContext ||
            store.isAffordabilityModeFocused ||
            normClean == normalize(detectedURL!.absoluteString) ||
            normClean.contains("isso") ||
            normClean.contains("esse") ||
            normClean.contains("produto") ||
            normClean.contains("link")
        )

        let affirmativePhrases = [
            "lancar compra", "lancar a compra", "lancar compra recomendada",
            "prosseguir e preparar lancamento", "preparar lancamento",
            "quero lancar", "pode lancar", "criar transacao", "criar a transacao",
            "pode criar", "confirmar compra", "gravar transacao", "registrar compra"
        ]
        let exactShortAffirmatives: Set<String> = [
            "sim", "sim!", "quero", "pode", "claro", "bora", "vamos", "ok", "beleza", "fechado", "prosseguir"
        ]
        let isAffirmative = hasRecentReport && (
            affirmativePhrases.contains { normClean.contains($0) } ||
            exactShortAffirmatives.contains(normClean) ||
            normClean.hasPrefix("sim, ") ||
            normClean.hasPrefix("sim ") ||
            normClean.hasPrefix("pode lancar") ||
            normClean.hasPrefix("lanca ")
        )

        let cancelPhrases: Set<String> = ["nao", "nao obrigado", "deixa pra la", "cancelar", "agora nao"]
        let isCancel = (hasActivePendingContext || hasRecentReport) && cancelPhrases.contains(normClean)

        // Follow-ups que alteram a simulação anterior ("Testar pagamento à vista", "Simular em mais parcelas", "E em 6x?")
        let isSimulationVariantFollowUp = hasRecentReport && !isAffirmative && (
            normClean.contains("testar pagamento a vista") ||
            normClean.contains("simular em mais parcelas") ||
            normClean.hasPrefix("e a vista") ||
            normClean.hasPrefix("e no cartao") ||
            normClean.hasPrefix("e em ") ||
            (installments != nil && normClean.count <= 28)
        )

        let isContinuationSupplyingPrice = hasActivePendingContext && amount != nil

        let isIntent = hasDirectTrigger || hasURLPurchaseIntent || isContinuationSupplyingPrice || isSimulationVariantFollowUp || isAffirmative || (store.isAffordabilityModeFocused && (amount != nil || detectedURL != nil))

        let extractedName = extractCleanItemName(from: cleanText, url: detectedURL)

        return ParsedAffordabilityInput(
            isAffordabilityIntent: isIntent,
            itemName: extractedName,
            amount: amount,
            preferredMethod: method,
            installments: installments,
            targetDate: targetDate,
            productURL: detectedURL,
            matchedCardId: matchedCard?.id,
            matchedAccountId: matchedAccount?.id,
            matchedCategoryId: matchedCat?.id,
            isAffirmativeLaunch: isAffirmative,
            isNegativeCancel: isCancel
        )
    }

    // MARK: - Construção de Rascunho Editável para o Card de Confirmação

    public static func buildTransactionDraft(
        from report: AffordabilityReport,
        overrideMethod: AffordabilityPaymentMethod? = nil,
        overrideInstallments: Int? = nil,
        overrideDate: Date? = nil,
        overrideCardId: UUID? = nil,
        overrideAccountId: UUID? = nil,
        overrideCategoryId: UUID? = nil,
        store: FinancialDataStore
    ) -> AffordabilityTransactionDraft {
        let chosenMethod: AffordabilityLaunchMode = {
            if overrideCardId != nil { return .creditCard }
            if overrideAccountId != nil && overrideInstallments == nil { return .cash }
            if let m = overrideMethod {
                switch m {
                case .cash: return .cash
                case .creditCard: return .creditCard
                case .financing: return .recurring
                case .auto: break
                }
            }
            switch report.query.preferredMethod {
            case .cash:
                return .cash
            case .creditCard:
                return .creditCard
            case .financing:
                return .recurring
            case .auto:
                if report.cashOption.isViableOnTargetDate {
                    return .cash
                } else if report.creditCardOption.isViable {
                    return .creditCard
                } else if report.cashOption.nextSafeDate != nil {
                    return .cash
                } else if report.financingOption != nil {
                    return .recurring
                }
                return store.creditCards.isEmpty ? .cash : .creditCard
            }
        }()

        let resolvedDate: Date = {
            if let d = overrideDate { return d }
            if chosenMethod == .cash, !report.cashOption.isViableOnTargetDate, let safe = report.cashOption.nextSafeDate {
                return safe
            }
            return report.query.targetDate
        }()

        let resolvedInstallments: Int = {
            if let inst = overrideInstallments { return max(1, min(24, inst)) }
            switch chosenMethod {
            case .cash:
                return 1
            case .creditCard:
                return max(1, min(24, report.creditCardOption.recommendedInstallments))
            case .recurring:
                return max(1, min(24, report.financingOption?.termMonths ?? 12))
            }
        }()

        let resolvedCardId = overrideCardId
            ?? report.creditCardOption.recommendedCard?.cardId
            ?? store.creditCards.first?.id

        let resolvedAccountId = overrideAccountId
            ?? report.cashOption.recommendedAccountId
            ?? store.accounts.first?.id

        let resolvedAmount: Decimal = {
            if chosenMethod == .recurring, let fin = report.financingOption {
                return fin.estimatedMonthlyInstallment
            }
            return report.query.amount
        }()

        let urlStr = report.query.productURL?.absoluteString ?? ""
        let defaultNotes = urlStr.isEmpty
            ? "Simulado via assistente 'Posso Comprar Isso?'"
            : "Link do produto: \(urlStr)"

        return AffordabilityTransactionDraft(
            itemName: report.query.itemName,
            amount: resolvedAmount,
            launchMode: chosenMethod,
            date: resolvedDate,
            accountId: resolvedAccountId,
            creditCardId: resolvedCardId,
            installments: resolvedInstallments,
            categoryId: overrideCategoryId ?? report.resolvedCategoryId,
            productURLString: urlStr,
            notes: defaultNotes
        )
    }

    // MARK: - Resposta Markdown Determinística e Acionável

    public static func buildMarkdownResponse(for report: AffordabilityReport) -> String {
        var lines: [String] = []
        let amountStr = AffordabilityEngine.formatBRL(report.query.amount)

        switch report.verdict {
        case .approved:
            lines.append("### ✅ Sim, você pode comprar **\(report.query.itemName)** (\(amountStr))")
        case .approvedWithCaution:
            lines.append("### ⚠️ Compra possível com ajustes — **\(report.query.itemName)** (\(amountStr))")
        case .notRecommended:
            lines.append("### 🛑 Compra não recomendada agora — **\(report.query.itemName)** (\(amountStr))")
        }

        lines.append(report.recommendedActionSummary)
        lines.append("")
        lines.append("**Análise determinística das opções:**")
        lines.append("- **À Vista:** \(report.cashOption.summaryNote)")

        if report.creditCardOption.recommendedCard != nil {
            lines.append("- **Cartão de Crédito:** \(report.creditCardOption.summaryNote)")
        }
        if let fin = report.financingOption {
            lines.append("- **Financiamento:** \(fin.summaryNote)")
        }

        if !report.rejectionReasons.isEmpty {
            lines.append("")
            lines.append("**Motivos de atenção / restrição:**")
            for reason in report.rejectionReasons {
                lines.append("- \(reason)")
            }
        } else if !report.cautionNotes.isEmpty {
            lines.append("")
            lines.append("**Impacto em orçamentos e alertas:**")
            for note in report.cautionNotes {
                lines.append("- \(note)")
            }
        }

        lines.append("")
        if report.verdict == .notRecommended {
            lines.append("Se ainda assim decidir prosseguir com a compra, posso preparar o card de lançamento para sua revisão.")
        } else {
            lines.append("Deseja que eu prepare o **Card de Confirmação de Lançamento** para registrar essa compra?")
        }

        return lines.joined(separator: "\n")
    }

    public static func reportToDictionary(_ report: AffordabilityReport) -> [String: Any] {
        var dict: [String: Any] = [
            "itemName": report.query.itemName,
            "amountFormatted": AffordabilityEngine.formatBRL(report.query.amount),
            "amount": AffordabilityEngine.toDouble(report.query.amount),
            "verdict": report.verdict.rawValue,
            "verdictBadge": report.verdict.badgeTitle,
            "headline": report.headline,
            "recommendedActionSummary": report.recommendedActionSummary,
            "categoryName": report.resolvedCategoryName,
            "cashViableNow": report.cashOption.isViableOnTargetDate,
            "cashSummary": report.cashOption.summaryNote,
            "creditCardViable": report.creditCardOption.isViable,
            "creditCardRecommendedInstallments": report.creditCardOption.recommendedInstallments,
            "creditCardSummary": report.creditCardOption.summaryNote,
            "rejectionReasons": report.rejectionReasons,
            "cautionNotes": report.cautionNotes
        ]
        if let safe = report.cashOption.nextSafeDate {
            dict["cashNextSafeDate"] = BRLFormatters.shortDate(safe)
        }
        if let card = report.creditCardOption.recommendedCard {
            dict["recommendedCardName"] = card.cardName
            dict["recommendedCardAvailableLimit"] = AffordabilityEngine.formatBRL(card.availableLimit)
        }
        if let fin = report.financingOption {
            dict["financingInstallment"] = AffordabilityEngine.formatBRL(fin.estimatedMonthlyInstallment)
            dict["financingTermMonths"] = fin.termMonths
            dict["projectedDTIPercent"] = AffordabilityEngine.toDouble(fin.projectedDTIPercent)
            dict["financingSummary"] = fin.summaryNote
        }
        return dict
    }

    // MARK: - Helpers de Extração de Valores, Parcelas, Datas e Título

    public static func extractInstallments(from normalizedPrompt: String) -> Int? {
        let patterns = [
            #"(?:em\s+)?(\d{1,3})\s*x\b"#,
            #"(\d{1,3})\s*(?:vezes|parcelas)\b"#,
            #"(\d{2,3})\s*meses\b"#
        ]
        let nsRange = NSRange(normalizedPrompt.startIndex..<normalizedPrompt.endIndex, in: normalizedPrompt)
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let match = rx.firstMatch(in: normalizedPrompt, options: [], range: nsRange),
               match.numberOfRanges > 1,
               let r = Range(match.range(at: 1), in: normalizedPrompt),
               let val = Int(normalizedPrompt[r]),
               val >= 1 && val <= 360 {
                return val
            }
        }
        return nil
    }

    public static func extractPreferredMethod(from normalizedPrompt: String, installments: Int?) -> AffordabilityPaymentMethod? {
        if normalizedPrompt.contains("financiar") || normalizedPrompt.contains("financiamento") || normalizedPrompt.contains("financiado") {
            return .financing
        }
        if let inst = installments, inst > 24 {
            return .financing
        }
        if normalizedPrompt.contains("a vista") || normalizedPrompt.contains("no pix") || normalizedPrompt.contains("no debito") {
            return .cash
        }
        if normalizedPrompt.contains("cartao") || normalizedPrompt.contains("parcelad") || (installments ?? 0) >= 2 {
            return .creditCard
        }
        return nil
    }

    public static func extractAmountDecimal(from rawText: String, ignoringInstallments: Int?) -> Decimal? {
        // Remove URLs antes de procurar números para não capturar dígitos dentro do link
        var working = rawText
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(working.startIndex..<working.endIndex, in: working)
            working = detector.stringByReplacingMatches(in: working, options: [], range: range, withTemplate: " ")
        }

        // 1) Valores explícitos com R$ (ex: R$ 4.999,90 | R$ 12000 | R$ 5 mil)
        let explicitBRLPattern = #"R\$\s*(\d{1,3}(?:\.\d{3})+|\d+(?:[.,]\d{1,2})?)\s*(mil|k)?\b"#
        if let val = matchCurrencyWithMultiplier(pattern: explicitBRLPattern, in: working) {
            return val
        }

        // 2) Expressões com multiplicador "mil" ou "k" (ex: "5mil", "5 mil", "12 mil", "1,5 mil", "4.5k")
        let milPattern = #"\b(\d+(?:[.,]\d+)?)\s*(mil|k)\b"#
        if let rx = try? NSRegularExpression(pattern: milPattern, options: [.caseInsensitive]),
           let m = rx.firstMatch(in: working, options: [], range: NSRange(working.startIndex..<working.endIndex, in: working)),
           m.numberOfRanges > 1,
           let r = Range(m.range(at: 1), in: working) {
            let numStr = String(working[r]).replacingOccurrences(of: ",", with: ".")
            if let base = Decimal(string: numStr), base > .zero {
                return AffordabilityEngine.roundCents(base * Decimal(1000))
            }
        }

        // 3) Valores precedidos por "de ", "por ", "valor ", "custa ", "custando " (ex: "de 3.500,00" ou "por 1200")
        let prepPattern = #"(?:de|por|valor(?:\s+de)?|custa(?:ndo)?)\s+(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d{2,9}(?:[.,]\d{1,2})?)\b"#
        if let rx = try? NSRegularExpression(pattern: prepPattern, options: [.caseInsensitive]) {
            let nsRange = NSRange(working.startIndex..<working.endIndex, in: working)
            for m in rx.matches(in: working, options: [], range: nsRange) where m.numberOfRanges > 1 {
                if let r = Range(m.range(at: 1), in: working) {
                    // Ignora se for seguido imediatamente de "x" (ex: "de 12x")
                    let afterIdx = r.upperBound
                    let tail = working[afterIdx...].trimmingCharacters(in: .whitespaces).lowercased()
                    if tail.hasPrefix("x") || tail.hasPrefix("vezes") || tail.hasPrefix("parcelas") || tail.hasPrefix("meses") {
                        continue
                    }
                    if let parsed = parseRawNumberString(String(working[r])), parsed > .zero {
                        return parsed
                    }
                }
            }
        }

        // 4) Mensagem curta contendo apenas o valor (resposta de slot-filling: "4500", "3.299,90")
        let trimmedShort = working.trimmingCharacters(in: .whitespacesAndNewlines)
        let standalonePattern = #"^(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d{2,9}(?:[.,]\d{1,2})?)$"#
        if let rx = try? NSRegularExpression(pattern: standalonePattern),
           let m = rx.firstMatch(in: trimmedShort, options: [], range: NSRange(trimmedShort.startIndex..<trimmedShort.endIndex, in: trimmedShort)),
           let r = Range(m.range(at: 1), in: trimmedShort),
           let parsed = parseRawNumberString(String(trimmedShort[r])) {
            return parsed
        }

        return nil
    }

    private static func matchCurrencyWithMultiplier(pattern: String, in text: String) -> Decimal? {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = rx.firstMatch(in: text, options: [], range: NSRange(text.startIndex..<text.endIndex, in: text)),
              m.numberOfRanges > 1,
              let numRange = Range(m.range(at: 1), in: text) else {
            return nil
        }
        let hasMil: Bool = {
            guard m.numberOfRanges > 2, m.range(at: 2).location != NSNotFound else { return false }
            return true
        }()
        guard let base = parseRawNumberString(String(text[numRange])) else { return nil }
        return hasMil ? AffordabilityEngine.roundCents(base * Decimal(1000)) : base
    }

    private static func parseRawNumberString(_ str: String) -> Decimal? {
        let clean: String
        if str.contains(",") && str.contains(".") {
            clean = str.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else if str.contains(",") {
            clean = str.replacingOccurrences(of: ",", with: ".")
        } else if str.filter({ $0 == "." }).count > 1 {
            clean = str.replacingOccurrences(of: ".", with: "")
        } else if let dotIdx = str.firstIndex(of: "."), str.distance(from: dotIdx, to: str.endIndex) == 4 {
            // Ex: "4.500" (milhar brasileiro)
            clean = str.replacingOccurrences(of: ".", with: "")
        } else {
            clean = str
        }
        guard let dec = Decimal(string: clean), dec > .zero else { return nil }
        return AffordabilityEngine.roundCents(dec)
    }

    public static func extractTargetDate(from normalizedPrompt: String, referenceNow: Date, calendar: Calendar) -> Date? {
        if normalizedPrompt.contains("amanha") {
            return calendar.date(byAdding: .day, value: 1, to: referenceNow)
        }
        if normalizedPrompt.contains("hoje") {
            return referenceNow
        }

        // dd/MM/yyyy ou dd/MM
        let slashPattern = #"\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b"#
        if let rx = try? NSRegularExpression(pattern: slashPattern),
           let m = rx.firstMatch(in: normalizedPrompt, options: [], range: NSRange(normalizedPrompt.startIndex..<normalizedPrompt.endIndex, in: normalizedPrompt)),
           let dRange = Range(m.range(at: 1), in: normalizedPrompt),
           let mRange = Range(m.range(at: 2), in: normalizedPrompt),
           let day = Int(normalizedPrompt[dRange]),
           let month = Int(normalizedPrompt[mRange]),
           (1...31).contains(day), (1...12).contains(month) {
            var year = calendar.component(.year, from: referenceNow)
            if m.numberOfRanges > 3, m.range(at: 3).location != NSNotFound, let yRange = Range(m.range(at: 3), in: normalizedPrompt), let y = Int(normalizedPrompt[yRange]) {
                year = y < 100 ? (2000 + y) : y
            }
            return CreditCardEngine.clampedDate(year: year, month: month, day: day, calendar: calendar)
        }

        // "no dia 15" / "dia 20"
        let dayPattern = #"\bdia\s+(\d{1,2})\b"#
        if let rx = try? NSRegularExpression(pattern: dayPattern),
           let m = rx.firstMatch(in: normalizedPrompt, options: [], range: NSRange(normalizedPrompt.startIndex..<normalizedPrompt.endIndex, in: normalizedPrompt)),
           let dRange = Range(m.range(at: 1), in: normalizedPrompt),
           let day = Int(normalizedPrompt[dRange]),
           (1...31).contains(day) {
            let comps = calendar.dateComponents([.year, .month, .day], from: referenceNow)
            let curYear = comps.year ?? 2026
            let curMonth = comps.month ?? 1
            let curDay = comps.day ?? 1
            if day >= curDay {
                return CreditCardEngine.clampedDate(year: curYear, month: curMonth, day: day, calendar: calendar)
            } else {
                let next = CreditCardEngine.addMonths(1, toYear: curYear, month: curMonth)
                return CreditCardEngine.clampedDate(year: next.year, month: next.month, day: day, calendar: calendar)
            }
        }

        return nil
    }

    public static func extractCleanItemName(from rawText: String, url: URL?) -> String? {
        var text = rawText
        if let url {
            text = text.replacingOccurrences(of: url.absoluteString, with: " ")
        }

        let stripPatterns = [
            #"(?i)^.*?\b(?:posso|consigo|da\s+pra|da\s+para|vale\s+a\s+pena|quero)\s+(?:comprar|financiar|fazer|gastar)\s*"#,
            #"(?i)^(?:um|uma|o|a|esse|essa|este|esta)\s+"#,
            #"(?i)\b(?:por|de|no\s+valor\s+de|custando)\s*R?\$?\s*\d[\d.,]*\s*(?:mil|k)?\b.*$"#,
            #"(?i)\bR\$\s*\d[\d.,]*\s*(?:mil|k)?\b.*$"#,
            #"(?i)\b(?:em\s+)?\d{1,3}\s*(?:x|vezes|parcelas|meses)\b.*$"#,
            #"(?i)\b(?:a\s+vista|à\s+vista|no\s+pix|no\s+cartao|no\s+cartão|hoje|amanha|amanhã)\b.*$"#,
            #"[?!.]+$"#
        ]

        for pat in stripPatterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                text = rx.stringByReplacingMatches(
                    in: text,
                    options: [],
                    range: NSRange(text.startIndex..<text.endIndex, in: text),
                    withTemplate: ""
                ).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        let genericWords: Set<String> = ["isso", "isto", "algo", "produto", "item", "link", ""]
        let norm = normalize(text)
        if genericWords.contains(norm) || text.count < 2 {
            return nil
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Extensão FinancialDataStore: Abertura Contextual & Confirmação Explícita

extension FinancialDataStore {

    /// Abre o Chat IA Local já focado no modo "Posso Comprar Isso?" sem mutar nenhum dado financeiro.
    public func openAffordabilitySimulatorChat() {
        _ = requireInstalledLLM(forFeature: "Simulador 'Posso Comprar Isso?' com IA Local") {
            isAffordabilityModeFocused = true
            let welcomeMarker = "Posso Comprar Isso?"
            let lastAssistant = chatHistory.last(where: { $0.role == .assistant })?.content ?? ""
            if !lastAssistant.contains(welcomeMarker) {
                chatHistory.append(
                    ChatMessage(
                        role: .assistant,
                        content: """
                        🛍️ **Simulador "Posso Comprar Isso?" ativado!**
                        Descreva o que deseja comprar ou **cole o link do produto** (Amazon, Mercado Livre, KaBuM!, etc.). Eu calculo na hora o impacto no seu **Vale Intramês**, **limites/melhor dia dos cartões**, **parcelamento ideal** e **tetos de orçamento**.
                        """,
                        suggestedFollowUps: [
                            "Posso comprar um iPhone 15 de 4.800 em 10x?",
                            "Posso fazer uma compra de R$ 1.500 à vista hoje?",
                            "Posso financiar um veículo de 45 mil em 48x?"
                        ]
                    )
                )
                save()
            }
            isAIChatPresented = true
        }
    }

    /// Grava efetivamente a transação revisada no Card de Confirmação do Chat IA Local.
    @discardableResult
    public func commitAffordabilityDraft(
        _ draft: AffordabilityTransactionDraft,
        inMessageId messageId: UUID? = nil
    ) -> [FinancialTransaction] {
        let amountDouble = AffordabilityEngine.toDouble(draft.amount)
        guard amountDouble > 0 else { return [] }

        let cleanTitle = draft.itemName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Compra"
            : draft.itemName.trimmingCharacters(in: .whitespacesAndNewlines)

        var detailsParts: [String] = []
        let cleanNotes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = draft.productURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanNotes.isEmpty {
            detailsParts.append(cleanNotes)
        }
        if !cleanURL.isEmpty && !cleanNotes.contains(cleanURL) {
            detailsParts.append("Link: \(cleanURL)")
        }
        let finalDetails = detailsParts.joined(separator: " • ")

        let fallbackAccountId = draft.accountId ?? accounts.first?.id ?? UUID()
        let isTodayOrPast = calendar.startOfDay(for: draft.date) <= calendar.startOfDay(for: effectiveCurrentDate)

        let created: [FinancialTransaction]
        switch draft.launchMode {
        case .cash:
            created = createTransaction(
                name: cleanTitle,
                details: finalDetails,
                amount: amountDouble,
                date: draft.date,
                type: .expense,
                isPaid: isTodayOrPast,
                categoryId: draft.categoryId,
                accountId: fallbackAccountId,
                recurrenceMode: .single,
                installmentsOrMonthsCount: 1,
                referenceNow: effectiveCurrentDate
            )
        case .creditCard:
            let cardId = draft.creditCardId ?? creditCards.first?.id
            let count = max(1, min(24, draft.installments))
            created = createTransaction(
                name: cleanTitle,
                details: finalDetails,
                amount: amountDouble,
                date: draft.date,
                type: .expense,
                isPaid: true,
                categoryId: draft.categoryId,
                accountId: fallbackAccountId,
                recurrenceMode: count > 1 ? .installment : .single,
                installmentsOrMonthsCount: count,
                referenceNow: effectiveCurrentDate,
                creditCardId: cardId
            )
        case .recurring:
            let months = max(1, min(24, draft.installments))
            created = createTransaction(
                name: cleanTitle,
                details: finalDetails,
                amount: amountDouble,
                date: draft.date,
                type: .expense,
                isPaid: isTodayOrPast,
                categoryId: draft.categoryId,
                accountId: fallbackAccountId,
                recurrenceMode: .recurring,
                installmentsOrMonthsCount: months,
                recurrenceFrequency: .monthly,
                referenceNow: effectiveCurrentDate
            )
        }

        if let messageId,
           let idx = chatHistory.firstIndex(where: { $0.id == messageId }) {
            var updatedDraft = draft
            updatedDraft.isCommitted = true
            updatedDraft.committedTransactionIds = created.map(\.id)
            chatHistory[idx].affordabilityDraft = updatedDraft
            save()
        }

        return created
    }
}
