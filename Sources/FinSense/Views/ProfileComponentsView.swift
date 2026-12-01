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
