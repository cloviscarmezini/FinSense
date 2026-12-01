import SwiftUI

// MARK: - Profile Switcher Dropdown in Sidebar Header

public struct ProfileSwitcherMenuView: View {
    @ObservedObject public var store: FinancialDataStore
    @Environment(\.colorScheme) private var colorScheme
    public let onRequestCreateProfile: () -> Void
    public let onRequestManageProfiles: () -> Void

    public init(
        store: FinancialDataStore,
        onRequestCreateProfile: @escaping () -> Void,
        onRequestManageProfiles: @escaping () -> Void
    ) {
        self.store = store
        self.onRequestCreateProfile = onRequestCreateProfile
        self.onRequestManageProfiles = onRequestManageProfiles
    }

    public var body: some View {
        let active = store.activeProfile
        let accent = Color(hex: active.accentColorHex)

        Menu {
            ForEach(Array(store.selectableProfiles.enumerated()), id: \.element.id) { index, profile in
                Button {
                    store.switchActiveProfile(to: profile.id)
                } label: {
                    HStack {
                        Image(systemName: profile.icon)
                        Text(profile.isMain ? "\(profile.name) (Global)" : profile.name)
                        if index < 9 {
                            Text("  ⌥⌘\(index + 1)")
                        }
                        if profile.id == active.id {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }

            Divider()

            Button {
                onRequestCreateProfile()
            } label: {
                Label("Novo Perfil Secundário...", systemImage: "person.badge.plus")
            }

            Button {
                onRequestManageProfiles()
            } label: {
                Label("Gerenciar Perfis...", systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(accent.opacity(colorScheme == .dark ? 0.22 : 0.16))
                        .frame(width: 24, height: 24)
                    Image(systemName: active.icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(active.name)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(colorScheme == .dark ? .white : .primary)
                        .lineLimit(1)
                    Text(active.isMain ? "Workspace Global" : "Workspace Isolado")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.50) : .secondary)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.55) : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(accent.opacity(active.isMain ? 0.22 : 0.42), lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
    }
}

// MARK: - Context Indicator Pill for Secondary Profiles

public struct ProfileContextPillView: View {
    @ObservedObject public var store: FinancialDataStore
    @Environment(\.colorScheme) private var colorScheme

    public init(store: FinancialDataStore) {
        self.store = store
    }

    public var body: some View {
        if !store.isActiveProfileMain {
            let active = store.activeProfile
            let accent = Color(hex: active.accentColorHex)

            Menu {
                ForEach(store.selectableProfiles) { profile in
                    Button {
                        store.switchActiveProfile(to: profile.id)
                    } label: {
                        Label(
                            profile.isMain ? "Voltar para \(profile.name) (Global)" : profile.name,
                            systemImage: profile.icon
                        )
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(accent)
                        .frame(width: 7, height: 7)
                    Image(systemName: active.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("Perfil: \(active.name)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(colorScheme == .dark ? .white : .primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(accent.opacity(colorScheme == .dark ? 0.16 : 0.12))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(accent.opacity(0.38), lineWidth: 0.85)
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Workspace isolado ativo. Clique para alternar para outro perfil ou voltar para \(store.mainProfile.name).")
        }
    }
}

// MARK: - Create / Edit Profile Modal Sheet

public struct ProfileFormSheet: View {
    @ObservedObject public var store: FinancialDataStore
    public let existingProfile: FinancialProfile?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var name: String = ""
    @State private var selectedIcon: String = "person.fill"
    @State private var selectedColorHex: String = "#818CF8"
    @State private var switchImmediately: Bool = true

    private let iconOptions: [String] = [
        "person.fill", "person.2.fill", "heart.fill", "briefcase.fill",
        "house.fill", "graduationcap.fill", "airplane", "car.fill",
        "cart.fill", "pawprint.fill", "sparkles", "star.fill"
    ]

    private let colorOptions: [String] = [
        "#818CF8", "#2DD4BF", "#F472B6", "#FB923C",
        "#38BDF8", "#A78BFA", "#10B981", "#F59E0B"
    ]

    public init(store: FinancialDataStore, existingProfile: FinancialProfile? = nil) {
        self.store = store
        self.existingProfile = existingProfile
    }

    public var body: some View {
        let previewColor = Color(hex: selectedColorHex)

        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(previewColor.opacity(0.18))
                        .frame(width: 44, height: 44)
                    Image(systemName: selectedIcon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(previewColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(existingProfile == nil ? "Novo Perfil Financeiro" : "Editar Perfil")
                        .font(.title3.bold())
                    Text(
                        existingProfile == nil
                        ? "Workspace 100% isolado com Carteira Interna iniciada em R$ 0,00."
                        : "Personalize nome, ícone e cor do workspace."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Nome do Perfil")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextField("Ex.: Clovis, Brenda, Viagem, Consultório...", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Ícone")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(iconOptions, id: \.self) { sym in
                        let isSelected = selectedIcon == sym
                        Button {
                            selectedIcon = sym
                        } label: {
                            Image(systemName: sym)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isSelected ? previewColor : .secondary)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSelected ? previewColor.opacity(0.16) : (colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04)))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(isSelected ? previewColor.opacity(0.65) : Color.clear, lineWidth: 1.2)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Cor de Destaque")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    ForEach(colorOptions, id: \.self) { hex in
                        let isSelected = selectedColorHex.uppercased() == hex.uppercased()
                        Button {
                            selectedColorHex = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: isSelected ? 2.2 : 0)
                                )
                                .shadow(color: isSelected ? Color(hex: hex).opacity(0.5) : .clear, radius: 4)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }

            if existingProfile == nil {
                Toggle("Alternar para este perfil após criar", isOn: $switchImmediately)
                    .font(.subheadline)
            }

            HStack {
                Spacer()
                Button("Cancelar") {
                    dismiss()
                }
                Button(existingProfile == nil ? "Criar Perfil" : "Salvar") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    if var existing = existingProfile {
                        existing.name = trimmed
                        existing.icon = selectedIcon
                        existing.accentColorHex = selectedColorHex
                        store.updateProfile(existing)
                    } else {
                        let created = store.createSecondaryProfile(
                            name: trimmed,
                            icon: selectedIcon,
                            accentColorHex: selectedColorHex
                        )
                        if switchImmediately {
                            store.switchActiveProfile(to: created.id)
                        }
                    }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(previewColor)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 420)
        .onAppear {
            if let existing = existingProfile {
                name = existing.name
                selectedIcon = existing.icon
                selectedColorHex = existing.accentColorHex
            }
        }
    }
}

// MARK: - Profiles Management Section in SettingsView

public struct ProfilesManagementSectionView: View {
    @ObservedObject public var store: FinancialDataStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var showCreateSheet: Bool = false
    @State private var editingProfile: FinancialProfile? = nil
    @State private var profilePendingArchive: FinancialProfile? = nil

    public init(store: FinancialDataStore) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Perfis Financeiros Isolados (Workspaces)")
                        .font(.title3.bold())
                    Text("Separe despesas pessoais, viagens ou projetos em sub-ledgers independentes com repasses bidirecionais para o perfil principal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showCreateSheet = true
                } label: {
                    Label("Novo Perfil", systemImage: "person.badge.plus")
                }
                .buttonStyle(.borderedProminent)
            }

            // Perfil Principal (Global)
            let main = store.mainProfile
            profileRowCard(
                profile: main,
                subtitle: "Workspace Principal (Global) • Contas, Cartões, Investimentos e Contratos",
                balanceText: nil,
                canArchive: false
            )

            // Perfis Secundários Ativos
            if store.secondaryProfiles.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.2.circle")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("Nenhum perfil secundário criado")
                        .font(.headline)
                    Text("Crie um perfil secundário para gerenciar um orçamento isolado com Carteira Interna própria e repasses vinculados.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .bentoCard(padding: 16)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Perfis Secundários Ativos")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    ForEach(store.secondaryProfiles) { prof in
                        let wallet = store.internalWalletAccount(for: prof.id)
                        let bal = wallet.map { store.currentBalance(forAccount: $0.id) } ?? 0.0
                        profileRowCard(
                            profile: prof,
                            subtitle: wallet.map { "Carteira Interna: \($0.name)" } ?? "Carteira Interna isolada",
                            balanceText: BRLFormatters.currency(bal),
                            canArchive: true
                        )
                    }
                }
            }

            if !store.archivedSecondaryProfiles.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Perfis Arquivados")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    ForEach(store.archivedSecondaryProfiles) { prof in
                        HStack(spacing: 12) {
                            Image(systemName: prof.icon)
                                .foregroundStyle(Color(hex: prof.accentColorHex))
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color(hex: prof.accentColorHex).opacity(0.14)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(prof.name)
                                    .font(.subheadline.weight(.semibold))
                                Text("Arquivado • Histórico preservado")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Reativar") {
                                store.unarchiveProfile(prof.id)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .bentoCard(padding: 12)
                    }
                }
            }

            Spacer()
        }
        .sheet(isPresented: $showCreateSheet) {
            ProfileFormSheet(store: store)
        }
        .sheet(item: $editingProfile) { prof in
            ProfileFormSheet(store: store, existingProfile: prof)
        }
        .alert("Arquivar Perfil?", isPresented: Binding(
            get: { profilePendingArchive != nil },
            set: { if !$0 { profilePendingArchive = nil } }
        )) {
            Button("Cancelar", role: .cancel) { profilePendingArchive = nil }
            Button("Arquivar", role: .destructive) {
                if let target = profilePendingArchive {
                    store.archiveProfile(target.id)
                }
                profilePendingArchive = nil
            }
        } message: {
            if let target = profilePendingArchive {
                Text("O perfil \"\(target.name)\" será ocultado do seletor, mas todo o histórico de transações e repasses permanecerá preservado.")
            }
        }
    }

    @ViewBuilder
    private func profileRowCard(
        profile: FinancialProfile,
        subtitle: String,
        balanceText: String?,
        canArchive: Bool
    ) -> some View {
        let accent = Color(hex: profile.accentColorHex)
        let isActive = store.activeProfile.id == profile.id

        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accent.opacity(colorScheme == .dark ? 0.22 : 0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: profile.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(profile.name)
                        .font(.subheadline.weight(.bold))
                    if isActive {
                        Text("ATIVO")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(accent.opacity(0.16)))
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let balanceText {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Saldo na Carteira")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(balanceText)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(FinSenseTheme.emerald)
                }
                .padding(.trailing, 8)
            }

            if !isActive {
                Button("Acessar") {
                    store.switchActiveProfile(to: profile.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button {
                editingProfile = profile
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Editar perfil")

            if canArchive {
                Button(role: .destructive) {
                    profilePendingArchive = profile
                } label: {
                    Image(systemName: "archivebox")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Arquivar perfil")
            }
        }
        .bentoCard(padding: 14, accent: isActive ? accent : nil, isHighlighted: isActive)
    }
}

