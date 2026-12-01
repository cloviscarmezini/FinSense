import SwiftUI
import AppKit

// MARK: - 1. Card Visual de Veredito ("Posso Comprar Isso?" — Padrão Obsidian Bento)

public struct AffordabilityVerdictBentoCardView: View {
    public let report: AffordabilityReport
    public let onPrepareLaunch: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    public init(report: AffordabilityReport, onPrepareLaunch: @escaping () -> Void) {
        self.report = report
        self.onPrepareLaunch = onPrepareLaunch
    }

    private var verdictColor: Color {
        switch report.verdict {
        case .approved:
            return FinSenseTheme.emerald
        case .approvedWithCaution:
            return FinSenseTheme.amber
        case .notRecommended:
            return FinSenseTheme.coral
        }
    }

    private var verdictIcon: String {
        switch report.verdict {
        case .approved:
            return "checkmark.seal.fill"
        case .approvedWithCaution:
            return "exclamationmark.triangle.fill"
        case .notRecommended:
            return "xmark.octagon.fill"
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Cabeçalho: Badge Semântico + Produto + Valor
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Image(systemName: verdictIcon)
                                .font(.system(size: 11, weight: .bold))
                            Text(report.verdict.badgeTitle.uppercased())
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.5)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(verdictColor.opacity(0.16)))
                        .overlay(Capsule().strokeBorder(verdictColor.opacity(0.42), lineWidth: 0.75))
                        .foregroundStyle(verdictColor)

                        Text(report.resolvedCategoryName)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.05))
                            )
                            .foregroundStyle(.secondary)

                        if let url = report.query.productURL {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "link")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(ProductLinkExtractor.cleanDomain(from: url))
                                        .font(.caption2.weight(.medium))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(FinSenseTheme.cyan.opacity(0.12)))
                                .foregroundStyle(FinSenseTheme.cyan)
                            }
                            .buttonStyle(.plain)
                            .help(url.absoluteString)
                        }
                    }

                    Text(report.query.itemName)
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .lineLimit(2)

                    Text(report.headline)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 10)

                VStack(alignment: .trailing, spacing: 4) {
                    Text("VALOR TOTAL")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                    Text(AffordabilityEngine.formatBRL(report.query.amount))
                        .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(colorScheme == .dark ? .white : .primary)
                    Text("Data ref.: \(BRLFormatters.shortDate(report.query.targetDate))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            // Grade Comparativa Numérica: À Vista vs. Parcelado (+ Financiamento opcional)
            HStack(alignment: .top, spacing: 10) {
                cashComparisonSubCard
                cardComparisonSubCard
                if let fin = report.financingOption {
                    financingComparisonSubCard(fin)
                }
            }

            // Alertas de Orçamento / Tetos (se houver)
            if !report.budgetImpacts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(report.budgetImpacts) { impact in
                        HStack(spacing: 6) {
                            Image(systemName: "chart.pie.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(FinSenseTheme.amber)
                            Text(impact.formattedMessage)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(FinSenseTheme.amber.opacity(0.08))
                )
            }

            // Rodapé rápido para abrir Card de Confirmação
            HStack {
                Text("Simulação 100% read-only • Nenhum saldo foi alterado")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onPrepareLaunch) {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.rectangle.on.folder.fill")
                            .font(.system(size: 11))
                        Text("Preparar Lançamento")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: "#1E1E22") : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(verdictColor.opacity(0.35), lineWidth: 1)
        )
    }

    private var cashComparisonSubCard: some View {
        let cash = report.cashOption
        let statusTint = cash.isViableOnTargetDate
            ? FinSenseTheme.emerald
            : (cash.nextSafeDate != nil ? FinSenseTheme.amber : FinSenseTheme.coral)
        let statusLabel: String = {
            if cash.isViableOnTargetDate { return "Viável na data" }
            if let safe = cash.nextSafeDate { return "Seguro em \(BRLFormatters.shortDate(safe))" }
            return "Gera déficit"
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "banknote.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(statusTint)
                Text("À Vista")
                    .font(.caption.bold())
                Spacer()
                Text(statusLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(statusTint)
            }

            Text(AffordabilityEngine.formatBRL(report.query.amount))
                .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())

            VStack(alignment: .leading, spacing: 2) {
                Text("Mínimo intramês: \(AffordabilityEngine.formatBRL(cash.minimumBalanceAfterPurchase))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(cash.minimumBalanceAfterPurchase < .zero ? FinSenseTheme.coral : .secondary)
                Text("Fechamento c/ prov.: \(AffordabilityEngine.formatBRL(cash.projectedClosingWithProvisionsAfterPurchase))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(cash.projectedClosingWithProvisionsAfterPurchase < .zero ? FinSenseTheme.amber : .secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: "#18181B") : Color(hex: "#F5F5F7"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06), lineWidth: 0.75)
        )
    }

    private var cardComparisonSubCard: some View {
        let cardOpt = report.creditCardOption
        let tint = cardOpt.isViable ? FinSenseTheme.cyan : FinSenseTheme.coral

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "creditcard.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(tint)
                Text("Parcelado")
                    .font(.caption.bold())
                Spacer()
                Text(cardOpt.isViable ? "\(cardOpt.recommendedInstallments)x saudável" : "Indisponível")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
            }

            if let card = cardOpt.recommendedCard {
                Text("\(cardOpt.recommendedInstallments)x de \(AffordabilityEngine.formatBRL(cardOpt.regularInstallmentAmount))")
                    .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(card.cardName) • 1ª fat.: \(card.firstInvoiceLabel)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("Limite livre: \(AffordabilityEngine.formatBRL(card.availableLimit))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(card.fitsLimit ? .secondary : FinSenseTheme.coral)
                }
            } else {
                Text("Sem cartão")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text("Cadastre um cartão para simular parcelas.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: "#18181B") : Color(hex: "#F5F5F7"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06), lineWidth: 0.75)
        )
    }

    private func financingComparisonSubCard(_ fin: AffordabilityFinancingOption) -> some View {
        let tint = fin.isViable ? FinSenseTheme.indigo : FinSenseTheme.coral
        let dtiStr = String(format: "%.1f%%", AffordabilityEngine.toDouble(fin.projectedDTIPercent)).replacingOccurrences(of: ".", with: ",")

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "car.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(tint)
                Text("Financiamento")
                    .font(.caption.bold())
                Spacer()
                Text("DTI \(dtiStr)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
            }

            Text("\(fin.termMonths)x de \(AffordabilityEngine.formatBRL(fin.estimatedMonthlyInstallment))")
                .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())

            VStack(alignment: .leading, spacing: 2) {
                Text("Margem após parcela: \(AffordabilityEngine.formatBRL(fin.monthlyFreeMarginAfter))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(fin.monthlyFreeMarginAfter < .zero ? FinSenseTheme.coral : .secondary)
                Text("Juros totais: \(AffordabilityEngine.formatBRL(fin.totalInterestAmount))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: "#18181B") : Color(hex: "#F5F5F7"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06), lineWidth: 0.75)
        )
    }
}

// MARK: - 2. Card Editável de Confirmação de Lançamento (Obsidian Bento)

public struct AffordabilityLaunchConfirmationCardView: View {
    @ObservedObject public var store: FinancialDataStore
    public let messageId: UUID
    public let initialDraft: AffordabilityTransactionDraft

    @Environment(\.colorScheme) private var colorScheme
    @State private var itemName: String
    @State private var amountText: String
    @State private var launchMode: AffordabilityLaunchMode
    @State private var purchaseDate: Date
    @State private var selectedAccountId: UUID?
    @State private var selectedCardId: UUID?
    @State private var installments: Int
    @State private var selectedCategoryId: UUID
    @State private var productURLString: String
    @State private var notes: String
    @State private var validationMessage: String? = nil

    public init(
        store: FinancialDataStore,
        messageId: UUID,
        initialDraft: AffordabilityTransactionDraft
    ) {
        self.store = store
        self.messageId = messageId
        self.initialDraft = initialDraft
        _itemName = State(initialValue: initialDraft.itemName)
        let formattedDec = String(format: "%.2f", AffordabilityEngine.toDouble(initialDraft.amount)).replacingOccurrences(of: ".", with: ",")
        _amountText = State(initialValue: formattedDec)
        _launchMode = State(initialValue: initialDraft.launchMode)
        _purchaseDate = State(initialValue: initialDraft.date)
        _selectedAccountId = State(initialValue: initialDraft.accountId ?? store.accounts.first?.id)
        _selectedCardId = State(initialValue: initialDraft.creditCardId ?? store.creditCards.first?.id)
        _installments = State(initialValue: initialDraft.installments)
        _selectedCategoryId = State(initialValue: initialDraft.categoryId)
        _productURLString = State(initialValue: initialDraft.productURLString)
        _notes = State(initialValue: initialDraft.notes)
    }

    private var expenseCategories: [CategoryItem] {
        store.categories.filter { $0.type == .expense }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: initialDraft.isCommitted ? "checkmark.circle.fill" : "tray.and.arrow.down.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(initialDraft.isCommitted ? FinSenseTheme.emerald : FinSenseTheme.indigo)
                Text(initialDraft.isCommitted ? "Lançamento Confirmado e Gravado" : "Card de Confirmação de Lançamento")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                Spacer()
                if initialDraft.isCommitted {
                    Text("GRAVADO")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(FinSenseTheme.emerald.opacity(0.16)))
                        .foregroundStyle(FinSenseTheme.emerald)
                }
            }

            if initialDraft.isCommitted {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(initialDraft.itemName)
                            .font(.subheadline.bold())
                        Text("\(initialDraft.launchMode.displayTitle) • \(BRLFormatters.shortDate(initialDraft.date))\(initialDraft.installments > 1 ? " • \(initialDraft.installments)x" : "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(AffordabilityEngine.formatBRL(initialDraft.amount))
                        .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(FinSenseTheme.emerald)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(FinSenseTheme.emerald.opacity(0.08))
                )
            } else {
                // Linha 1: Descrição + Valor
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Descrição")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        TextField("Nome da compra", text: $itemName)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(launchMode == .recurring ? "Parcela Mensal (R$)" : "Valor Total (R$)")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        TextField("0,00", text: $amountText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 135)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Data")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        DatePicker("", selection: $purchaseDate, displayedComponents: .date)
                            .labelsHidden()
                    }
                }

                // Linha 2: Forma de Pagamento + Conta/Cartão + Parcelas + Categoria
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Forma")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        Picker("", selection: $launchMode) {
                            ForEach(AffordabilityLaunchMode.allCases) { mode in
                                Text(mode.displayTitle).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)
                    }

                    if launchMode == .creditCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Cartão")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            Picker("", selection: $selectedCardId) {
                                ForEach(store.creditCards) { card in
                                    Text(card.name).tag(Optional(card.id))
                                }
                            }
                            .labelsHidden()
                            .frame(minWidth: 130)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Parcelas")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            Picker("", selection: $installments) {
                                ForEach(1...24, id: \.self) { count in
                                    Text("\(count)x").tag(count)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 72)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Conta Bancária")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            Picker("", selection: $selectedAccountId) {
                                ForEach(store.accounts) { acc in
                                    Text(acc.name).tag(Optional(acc.id))
                                }
                            }
                            .labelsHidden()
                            .frame(minWidth: 140)
                        }

                        if launchMode == .recurring {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Meses")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $installments) {
                                    ForEach(2...24, id: \.self) { count in
                                        Text("\(count)m").tag(count)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 72)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Categoria")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        Picker("", selection: $selectedCategoryId) {
                            ForEach(expenseCategories) { cat in
                                Text(cat.name).tag(cat.id)
                            }
                        }
                        .labelsHidden()
                        .frame(minWidth: 130)
                    }
                }

                // Linha 3: Link do Produto / Observações
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Link do Produto (opcional)")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        TextField("https://...", text: $productURLString)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Observações")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        TextField("Notas adicionais...", text: $notes)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                if let validationMessage {
                    Text(validationMessage)
                        .font(.caption2)
                        .foregroundStyle(FinSenseTheme.coral)
                }

                HStack {
                    Text("A transação só será criada ao confirmar.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        commitTransaction()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text("Confirmar e Lançar")
                                .font(.caption.bold())
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(FinSenseTheme.indigo)
                        )
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: "#1E1E22") : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    (initialDraft.isCommitted ? FinSenseTheme.emerald : FinSenseTheme.indigo).opacity(0.40),
                    lineWidth: 1
                )
        )
    }

    private func commitTransaction() {
        let normalizedAmountStr = amountText
            .replacingOccurrences(of: "R$", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard let parsedDecimal = Decimal(string: normalizedAmountStr), parsedDecimal > .zero else {
            validationMessage = "Informe um valor monetário válido maior que zero."
            return
        }
        if launchMode == .creditCard && selectedCardId == nil {
            validationMessage = "Selecione um cartão de crédito ou altere para À Vista."
            return
        }
        if launchMode != .creditCard && selectedAccountId == nil {
            validationMessage = "Cadastre ou selecione uma conta bancária."
            return
        }
        validationMessage = nil

        let updatedDraft = AffordabilityTransactionDraft(
            id: initialDraft.id,
            itemName: itemName,
            amount: AffordabilityEngine.roundCents(parsedDecimal),
            launchMode: launchMode,
            date: purchaseDate,
            accountId: selectedAccountId,
            creditCardId: selectedCardId,
            installments: launchMode == .cash ? 1 : installments,
            categoryId: selectedCategoryId,
            productURLString: productURLString,
            notes: notes,
            isCommitted: false
        )
        _ = store.commitAffordabilityDraft(updatedDraft, inMessageId: messageId)
    }
}
