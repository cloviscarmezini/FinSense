import SwiftUI

// MARK: - Interactive Drill-Down Inspector (Right-Side Sliding Panel)

public enum AnalyticsDrillDownSortOrder: String, CaseIterable, Identifiable {
    case dateDescending = "Mais Recentes"
    case amountDescending = "Maior Valor"
    case amountAscending = "Menor Valor"

    public var id: String { rawValue }
}

public struct AnalyticsDrillDownInspectorView: View {
    public let store: FinancialDataStore
    public let payload: AnalyticsDrillDownPayload
    public let onEditTransaction: (FinancialTransaction) -> Void
    public let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var sortOrder: AnalyticsDrillDownSortOrder = .dateDescending

    private var sortedTransactions: [FinancialTransaction] {
        switch sortOrder {
        case .dateDescending:
            return payload.transactions.sorted { $0.date > $1.date }
        case .amountDescending:
            return payload.transactions.sorted {
                store.effectiveTransactionAmountInBRL(for: $0) > store.effectiveTransactionAmountInBRL(for: $1)
            }
        case .amountAscending:
            return payload.transactions.sorted {
                store.effectiveTransactionAmountInBRL(for: $0) < store.effectiveTransactionAmountInBRL(for: $1)
            }
        }
    }

    public var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
                .frame(width: 1)

            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(payload.title)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .lineLimit(2)
                        Text(payload.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(FinSenseTheme.glassFill(for: colorScheme)))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                    .help("Fechar Inspector (Esc)")
                }

                // Summary Strip (Total, Qtd, Ticket Médio)
                HStack(spacing: 8) {
                    summaryBox(title: "Total", value: BRLFormatters.currency(payload.totalAmountBRL), color: FinSenseTheme.cyan)
                    summaryBox(title: "Qtd.", value: "\(payload.transactions.count)x", color: .primary)
                    summaryBox(title: "Ticket Médio", value: BRLFormatters.currency(payload.averageTicketBRL), color: FinSenseTheme.indigo)
                }

                // Sort Picker
                HStack {
                    Text("Ordenar")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Ordenar", selection: $sortOrder) {
                        ForEach(AnalyticsDrillDownSortOrder.allCases) { order in
                            Text(order.rawValue).tag(order)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 145)
                }

                Divider()
                    .opacity(0.45)

                // Scrollable Transactions List
                if sortedTransactions.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "tray")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("Nenhum lançamento vinculado a este ponto.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(sortedTransactions) { tx in
                                inspectorRow(tx)
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            }
            .padding(16)
            .frame(width: 365)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(FinSenseTheme.sidebarBackground(for: colorScheme))
        }
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    @ViewBuilder
    private func summaryBox(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(FinSenseTheme.elevatedSurface(for: colorScheme)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(FinSenseTheme.cardBorder(for: colorScheme), lineWidth: 0.5))
    }

    @ViewBuilder
    private func inspectorRow(_ tx: FinancialTransaction) -> some View {
        let cat = store.category(for: tx.categoryId)
        let card = store.creditCard(for: tx.creditCardId)
        let acc = store.account(for: tx.accountId)
        let amt = store.effectiveTransactionAmountInBRL(for: tx)

        HStack(spacing: 10) {
            CategoryBadgeView(category: cat, size: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(tx.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(BRLFormatters.shortDate(tx.date))
                    if let card, tx.isCreditCardExpense {
                        Text("• 💳 \(card.name)")
                    } else if let acc {
                        Text("• \(acc.name)")
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 3) {
                Text((tx.type == .expense ? "- " : "+ ") + BRLFormatters.currency(amt))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(tx.type == .expense ? FinSenseTheme.coral : FinSenseTheme.emerald)
                    .monospacedDigit()

                Button {
                    onEditTransaction(tx)
                } label: {
                    Text("Editar")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FinSenseTheme.indigo)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(FinSenseTheme.elevatedSurface(for: colorScheme)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(FinSenseTheme.cardBorder(for: colorScheme), lineWidth: 0.5))
    }
}
