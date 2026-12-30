import SwiftUI

// MARK: - Shared Pet Care Error Helper

enum PetCareErrorHelper {
    static func isForbidden(_ error: Error) -> Bool {
        PetCareLogState.isAccessDeniedError(error)
    }

    static func isNotFound(_ error: Error) -> Bool {
        if case let APIError.server(status, _) = error {
            return status == 404
        }
        return false
    }

    static func isUnauthorized(_ error: Error) -> Bool {
        if case APIError.unauthorized = error {
            return true
        }
        if case let APIError.server(status, _) = error {
            return status == 401
        }
        return false
    }

    static func isCancellation(_ error: Error) -> Bool {
        Task.isCancelled
            || error is CancellationError
            || (error as? URLError)?.code == .cancelled
    }

    static func friendlyMessage(_ error: Error, isChinese: Bool) -> String {
        if let validationError = error as? PetCareRecordFormDraft.ValidationError,
           let description = validationError.errorDescription {
            return description
        }
        if let weightError = error as? PetWeightFormDraft.ValidationError,
           let description = weightError.errorDescription {
            return description
        }
        if let apiError = error as? APIError {
            switch apiError {
            case .unauthorized:
                return isChinese ? "登录状态已过期，请重新登录" : "Session expired. Please sign in again."
            case .server(_, let message) where !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                return message
            default:
                return apiError.errorDescription ?? apiError.localizedDescription
            }
        }
        return error.localizedDescription
    }
}

// MARK: - Care Record Create / Edit Sheet

struct PetCareRecordEditorSheet: View {
    let pet: Pet
    let session: AppSession
    let apiRepo: RemoteAPIRepository
    let liveScopeBox: PetCareLiveScopeBox
    let editingRecord: PetCareRecordDto?
    let canDelete: Bool
    let onSaved: (PetCareRecordDto, Bool, PetCareMutationScope) -> Void
    let onDeleted: (String, PetCareMutationScope) -> Void
    let onDeleteNotFound: (PetCareMutationScope) -> Void
    let onAccessDenied: (PetCareMutationScope) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var openedAccountId: UUID?
    @State private var openedPetId: UUID
    @State private var draft: PetCareRecordFormDraft
    @State private var hasNextDueReminder: Bool
    @State private var nextDuePickerDate: Date
    @State private var validationMessage: String? = nil
    @State private var isSaving: Bool = false
    @State private var isDeleting: Bool = false
    @State private var showDeleteConfirm: Bool = false

    private var isEditing: Bool {
        editingRecord != nil
    }

    private var isBusy: Bool {
        isSaving || isDeleting
    }

    init(
        pet: Pet,
        session: AppSession,
        apiRepo: RemoteAPIRepository,
        liveScopeBox: PetCareLiveScopeBox,
        initialCategory: PetCareCategory = .vaccine,
        editingRecord: PetCareRecordDto? = nil,
        canDelete: Bool = false,
        onSaved: @escaping (PetCareRecordDto, Bool, PetCareMutationScope) -> Void,
        onDeleted: @escaping (String, PetCareMutationScope) -> Void = { _, _ in },
        onDeleteNotFound: @escaping (PetCareMutationScope) -> Void = { _ in },
        onAccessDenied: @escaping (PetCareMutationScope) -> Void
    ) {
        self.pet = pet
        self.session = session
        self.apiRepo = apiRepo
        self.liveScopeBox = liveScopeBox
        self.editingRecord = editingRecord
        self.canDelete = canDelete
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        self.onDeleteNotFound = onDeleteNotFound
        self.onAccessDenied = onAccessDenied

        self._openedAccountId = State(initialValue: session.currentUserId)
        self._openedPetId = State(initialValue: pet.id)

        if let editingRecord {
            let initialDraft = PetCareRecordFormDraft(editing: editingRecord)
            let fallbackDue = Calendar.current.date(byAdding: .month, value: 1, to: editingRecord.performedAt)
                ?? editingRecord.performedAt
            self._draft = State(initialValue: initialDraft)
            self._hasNextDueReminder = State(initialValue: editingRecord.nextDueAt != nil)
            self._nextDuePickerDate = State(initialValue: editingRecord.nextDueAt ?? max(editingRecord.performedAt, fallbackDue))
        } else {
            let now = Date()
            let defaultDue = Calendar.current.date(byAdding: .month, value: 1, to: now) ?? now
            self._draft = State(initialValue: PetCareRecordFormDraft(category: initialCategory, performedAt: now))
            self._hasNextDueReminder = State(initialValue: false)
            self._nextDuePickerDate = State(initialValue: defaultDue)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    categorySection
                    titleSection
                    datesSection
                    optionalDetailsSection

                    if let validationMessage {
                        PetCareEditorErrorBanner(message: validationMessage)
                    }

                    actionButtonsSection
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(
                isEditing
                    ? session.t("编辑护理记录", "Edit Care Record")
                    : session.t("新增护理记录", "New Care Record")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Theme.canvas, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkPrimary)
                    .disabled(isBusy)
                }
            }
            .confirmationDialog(
                session.t("确认删除这条护理记录吗？", "Delete this care record?"),
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button(session.t("确认删除", "Delete"), role: .destructive) {
                    guard let scope = captureMutationScope() else { return }
                    Task { await performDelete(scope: scope) }
                }
                Button(session.t("取消", "Cancel"), role: .cancel) {}
            } message: {
                Text(session.t("删除后无法恢复。", "This action cannot be undone."))
            }
        }
        .interactiveDismissDisabled(isBusy)
        .onChange(of: session.currentUserId) { _, newAccountId in
            if newAccountId != openedAccountId {
                dismiss()
            }
        }
        .onChange(of: session.isLoggedIn) { _, isLoggedIn in
            if !isLoggedIn {
                dismiss()
            }
        }
        .onChange(of: hasNextDueReminder) { _, isEnabled in
            validationMessage = nil
            if isEnabled {
                if nextDuePickerDate < draft.performedAt {
                    nextDuePickerDate = draft.performedAt
                }
                draft.nextDueAt = nextDuePickerDate
            } else {
                draft.nextDueAt = nil
            }
        }
        .onChange(of: draft.performedAt) { _, newPerformedAt in
            validationMessage = nil
            if hasNextDueReminder && nextDuePickerDate < newPerformedAt {
                nextDuePickerDate = newPerformedAt
                draft.nextDueAt = newPerformedAt
            }
        }
        .onChange(of: nextDuePickerDate) { _, newDueDate in
            validationMessage = nil
            if hasNextDueReminder {
                draft.nextDueAt = newDueDate
            }
        }
    }

    // MARK: - Form Sections

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(session.t("护理类别", "Category"))
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

            CareCategorySelectorGrid(
                selected: $draft.category,
                isChinese: session.isChinese,
                isDisabled: isBusy,
                onSelect: {
                    session.hapticSelectionCount &+= 1
                    validationMessage = nil
                }
            )
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(session.t("护理事项", "Title"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                Text("*")
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.accentHeart)
                Spacer()
                Text("\(draft.title.count)/\(PetCareRecordFormDraft.maxTitleLength)")
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(
                        draft.title.count > PetCareRecordFormDraft.maxTitleLength
                            ? Theme.accentHeart
                            : Theme.inkTertiary
                    )
            }

            TextField(
                session.t("例如：妙三多年度疫苗、体内外驱虫", "e.g., Annual vaccine, monthly deworming"),
                text: $draft.title
            )
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.inkPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
            .disabled(isBusy)
            .onChange(of: draft.title) { _, _ in
                validationMessage = nil
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }

    private var datesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            DatePicker(
                selection: $draft.performedAt,
                displayedComponents: .date
            ) {
                Label(
                    session.t("发生日期", "Performed Date"),
                    systemImage: "calendar"
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)
            }
            .tint(Theme.action)
            .disabled(isBusy)

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)

            Toggle(isOn: $hasNextDueReminder) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(
                        session.t("设置下次提醒日期", "Set Next Reminder Date"),
                        systemImage: "bell.badge"
                    )
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)

                    Text(
                        hasNextDueReminder
                            ? session.t("到期前 7 天将在顶部醒目提醒", "Highlighted 7 days before due date")
                            : session.t("关闭后不会生成到期提醒", "Turn off to clear reminder")
                    )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkTertiary)
                }
            }
            .tint(Theme.action)
            .disabled(isBusy)

            if hasNextDueReminder {
                DatePicker(
                    selection: $nextDuePickerDate,
                    in: draft.performedAt...,
                    displayedComponents: .date
                ) {
                    Label(
                        session.t("下次提醒", "Next Due"),
                        systemImage: "clock.badge.checkmark"
                    )
                    .font(Theme.Typography.labelMedium)
                    .foregroundStyle(Theme.action)
                }
                .tint(Theme.action)
                .disabled(isBusy)
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }

    private var optionalDetailsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack {
                    Text(session.t("医院 / 门店（选填）", "Clinic / Store (Optional)"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                    Spacer()
                    Text("\(draft.clinicName.count)/\(PetCareRecordFormDraft.maxClinicNameLength)")
                        .font(Theme.Typography.meta)
                        .monospacedDigit()
                        .foregroundStyle(
                            draft.clinicName.count > PetCareRecordFormDraft.maxClinicNameLength
                                ? Theme.accentHeart
                                : Theme.inkTertiary
                        )
                }

                TextField(
                    session.t("例如：瑞鹏宠物医院 / 小院洗护", "e.g., Sunny Vet Clinic"),
                    text: $draft.clinicName
                )
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                .disabled(isBusy)
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack {
                    Text(session.t("备注（选填）", "Notes (Optional)"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                    Spacer()
                    Text("\(draft.note.count)/\(PetCareRecordFormDraft.maxNoteLength)")
                        .font(Theme.Typography.meta)
                        .monospacedDigit()
                        .foregroundStyle(
                            draft.note.count > PetCareRecordFormDraft.maxNoteLength
                                ? Theme.accentHeart
                                : Theme.inkTertiary
                        )
                }

                TextField(
                    session.t("记录批号、医生建议、护理反应等", "Batch number, vet advice, reactions..."),
                    text: $draft.note,
                    axis: .vertical
                )
                .lineLimit(3...6)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                .disabled(isBusy)
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }

    private var actionButtonsSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Button {
                guard let scope = captureMutationScope() else { return }
                Task { await performSave(scope: scope) }
            } label: {
                HStack(spacing: 8) {
                    if isSaving {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    Text(
                        isEditing
                            ? session.t("保存修改", "Save Changes")
                            : session.t("保存护理记录", "Save Care Record")
                    )
                    .font(Theme.Typography.label)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.98))
            .disabled(isBusy)

            if isEditing && canDelete {
                Button {
                    session.hapticSelectionCount &+= 1
                    showDeleteConfirm = true
                } label: {
                    HStack(spacing: 6) {
                        if isDeleting {
                            ProgressView()
                                .tint(Theme.accentHeart)
                        } else {
                            Image(systemName: "trash")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(session.t("删除该记录", "Delete Record"))
                            .font(Theme.Typography.label)
                    }
                    .foregroundStyle(Theme.accentHeart)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.card, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Theme.accentHeart.opacity(0.4), lineWidth: 1)
                    )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.98))
                .disabled(isBusy)
            }
        }
        .padding(.top, Theme.Spacing.xs)
    }

    // MARK: - Scoped Mutations

    private func captureMutationScope() -> PetCareMutationScope? {
        guard !isBusy,
              session.isLoggedIn,
              let currentAccountId = session.currentUserId,
              let openedAccountId,
              currentAccountId == openedAccountId,
              pet.id == openedPetId else {
            return nil
        }
        let currentGen = apiRepo.api.sessionGeneration
        guard let scope = liveScopeBox.makeMutationScope(sessionGeneration: currentGen),
              scope.accountId == currentAccountId,
              scope.petId == pet.id,
              liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else {
            return nil
        }
        return scope
    }

    private func isScopeValid(_ scope: PetCareMutationScope) -> Bool {
        guard session.isLoggedIn,
              let currentAccountId = session.currentUserId,
              let openedAccountId,
              currentAccountId == openedAccountId,
              pet.id == openedPetId else {
            return false
        }
        return liveScopeBox.matches(
            scope,
            currentSessionGeneration: apiRepo.api.sessionGeneration
        )
    }

    private func performSave(scope: PetCareMutationScope) async {
        guard !isBusy, isScopeValid(scope) else { return }

        // Ensure draft.nextDueAt reflects toggle synchronously before validation.
        var workingDraft = draft
        workingDraft.nextDueAt = hasNextDueReminder ? nextDuePickerDate : nil

        validationMessage = nil

        if let original = editingRecord {
            let patchRequest: UpdatePetCareRecordRequestDto
            do {
                patchRequest = try workingDraft.validatedUpdateRequest(from: original)
            } catch {
                validationMessage = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
                return
            }

            guard let recordUUID = original.recordUUID else {
                validationMessage = session.t("记录标识无效，请刷新重试", "Invalid record ID. Please refresh.")
                return
            }

            isSaving = true
            defer { isSaving = false }

            do {
                let updated = try await apiRepo.updatePetCareRecord(
                    petId: pet.id,
                    recordId: recordUUID,
                    request: patchRequest,
                    expectedAccountId: scope.accountId,
                    expectedSessionGen: scope.sessionGeneration,
                    liveScopeBox: liveScopeBox
                )
                guard isScopeValid(scope) else { return }
                onSaved(updated, true, scope)
                dismiss()
            } catch {
                handleError(error, scope: scope, isDelete: false)
            }
        } else {
            let createRequest: CreatePetCareRecordRequestDto
            do {
                createRequest = try workingDraft.validatedCreateRequest()
            } catch {
                validationMessage = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
                return
            }

            isSaving = true
            defer { isSaving = false }

            do {
                let created = try await apiRepo.createPetCareRecord(
                    petId: pet.id,
                    request: createRequest,
                    expectedAccountId: scope.accountId,
                    expectedSessionGen: scope.sessionGeneration,
                    liveScopeBox: liveScopeBox
                )
                guard isScopeValid(scope) else { return }
                onSaved(created, false, scope)
                dismiss()
            } catch {
                handleError(error, scope: scope, isDelete: false)
            }
        }
    }

    private func performDelete(scope: PetCareMutationScope) async {
        guard !isBusy,
              canDelete,
              let original = editingRecord,
              let recordUUID = original.recordUUID,
              isScopeValid(scope) else {
            return
        }

        validationMessage = nil
        isDeleting = true
        defer { isDeleting = false }

        do {
            let response = try await apiRepo.deletePetCareRecord(
                petId: pet.id,
                recordId: recordUUID,
                expectedAccountId: scope.accountId,
                expectedSessionGen: scope.sessionGeneration,
                liveScopeBox: liveScopeBox
            )
            guard isScopeValid(scope) else { return }
            let deletedId = response.id.isEmpty ? original.id : response.id
            onDeleted(deletedId, scope)
            dismiss()
        } catch {
            handleError(error, scope: scope, isDelete: true)
        }
    }

    private func handleError(_ error: Error, scope: PetCareMutationScope, isDelete: Bool) {
        guard isScopeValid(scope) else { return }
        if PetCareLogState.isAccessDeniedError(error) {
            onAccessDenied(scope)
            dismiss()
            return
        }
        if PetCareErrorHelper.isCancellation(error) {
            return
        }
        let message = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
        if isDelete && PetCareErrorHelper.isNotFound(error) {
            onDeleteNotFound(scope)
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: message,
                tint: Theme.accentHeart
            )
            dismiss()
            return
        }
        validationMessage = message
        session.showToast(
            icon: "exclamationmark.triangle.fill",
            text: message,
            tint: Theme.accentHeart
        )
    }
}

// MARK: - Weight Record Create Sheet

struct PetWeightEditorSheet: View {
    let pet: Pet
    let session: AppSession
    let apiRepo: RemoteAPIRepository
    let liveScopeBox: PetCareLiveScopeBox
    let onSaved: (PetWeightRecordDto, PetCareMutationScope) -> Void
    let onAccessDenied: (PetCareMutationScope) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var openedAccountId: UUID?
    @State private var openedPetId: UUID
    @State private var draft: PetWeightFormDraft
    @State private var validationMessage: String? = nil
    @State private var isSaving: Bool = false

    init(
        pet: Pet,
        session: AppSession,
        apiRepo: RemoteAPIRepository,
        liveScopeBox: PetCareLiveScopeBox,
        onSaved: @escaping (PetWeightRecordDto, PetCareMutationScope) -> Void,
        onAccessDenied: @escaping (PetCareMutationScope) -> Void
    ) {
        self.pet = pet
        self.session = session
        self.apiRepo = apiRepo
        self.liveScopeBox = liveScopeBox
        self.onSaved = onSaved
        self.onAccessDenied = onAccessDenied
        self._openedAccountId = State(initialValue: session.currentUserId)
        self._openedPetId = State(initialValue: pet.id)
        self._draft = State(initialValue: PetWeightFormDraft())
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    weightInputCard
                    dateAndNoteCard

                    if let validationMessage {
                        PetCareEditorErrorBanner(message: validationMessage)
                    }

                    saveButton
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(session.t("记录体重", "Record Weight"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Theme.canvas, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkPrimary)
                    .disabled(isSaving)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .onChange(of: session.currentUserId) { _, newAccountId in
            if newAccountId != openedAccountId {
                dismiss()
            }
        }
        .onChange(of: session.isLoggedIn) { _, isLoggedIn in
            if !isLoggedIn {
                dismiss()
            }
        }
    }

    private var weightInputCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(session.t("宠物体重", "Pet Weight"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                Text("*")
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.accentHeart)
                Spacer()
                Text(session.t("范围 0.05 – 150.00 kg", "Range 0.05 – 150.00 kg"))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkTertiary)
            }

            HStack(spacing: Theme.Spacing.sm) {
                TextField("0.00", text: $draft.weightInput)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkPrimary)
                    .disabled(isSaving)
                    .onChange(of: draft.weightInput) { _, _ in
                        validationMessage = nil
                    }

                Text("kg")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.tint, in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }

    private var dateAndNoteCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            DatePicker(
                selection: $draft.recordedAt,
                displayedComponents: .date
            ) {
                Label(
                    session.t("测量日期", "Measured Date"),
                    systemImage: "calendar"
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)
            }
            .tint(Theme.action)
            .disabled(isSaving)

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack {
                    Text(session.t("备注（选填）", "Note (Optional)"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                    Spacer()
                    Text("\(draft.note.count)/\(PetWeightFormDraft.maxNoteLength)")
                        .font(Theme.Typography.meta)
                        .monospacedDigit()
                        .foregroundStyle(
                            draft.note.count > PetWeightFormDraft.maxNoteLength
                                ? Theme.accentHeart
                                : Theme.inkTertiary
                        )
                }

                TextField(
                    session.t("例如：换粮后、绝育后、体检称重", "e.g., After new food, post-neuter"),
                    text: $draft.note,
                    axis: .vertical
                )
                .lineLimit(2...4)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                .disabled(isSaving)
                .onChange(of: draft.note) { _, _ in
                    validationMessage = nil
                }
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }

    private var saveButton: some View {
        Button {
            guard let scope = captureMutationScope() else { return }
            Task { await performSave(scope: scope) }
        } label: {
            HStack(spacing: 8) {
                if isSaving {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(session.t("保存体重记录", "Save Weight"))
                    .font(Theme.Typography.label)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.action, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(isSaving)
    }

    private func captureMutationScope() -> PetCareMutationScope? {
        guard !isSaving,
              session.isLoggedIn,
              let currentAccountId = session.currentUserId,
              let openedAccountId,
              currentAccountId == openedAccountId,
              pet.id == openedPetId else {
            return nil
        }
        let currentGen = apiRepo.api.sessionGeneration
        guard let scope = liveScopeBox.makeMutationScope(sessionGeneration: currentGen),
              scope.accountId == currentAccountId,
              scope.petId == pet.id,
              liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else {
            return nil
        }
        return scope
    }

    private func isScopeValid(_ scope: PetCareMutationScope) -> Bool {
        guard session.isLoggedIn,
              let currentAccountId = session.currentUserId,
              let openedAccountId,
              currentAccountId == openedAccountId,
              pet.id == openedPetId else {
            return false
        }
        return liveScopeBox.matches(
            scope,
            currentSessionGeneration: apiRepo.api.sessionGeneration
        )
    }

    private func performSave(scope: PetCareMutationScope) async {
        guard !isSaving, isScopeValid(scope) else { return }

        let request: CreatePetWeightRecordRequestDto
        do {
            request = try draft.validatedCreateRequest()
        } catch {
            validationMessage = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
            return
        }

        validationMessage = nil
        isSaving = true
        defer { isSaving = false }

        do {
            let created = try await apiRepo.createPetWeightRecord(
                petId: pet.id,
                request: request,
                expectedAccountId: scope.accountId,
                expectedSessionGen: scope.sessionGeneration,
                liveScopeBox: liveScopeBox
            )
            guard isScopeValid(scope) else { return }
            onSaved(created, scope)
            dismiss()
        } catch {
            guard isScopeValid(scope) else { return }
            if PetCareLogState.isAccessDeniedError(error) {
                onAccessDenied(scope)
                dismiss()
                return
            }
            if PetCareErrorHelper.isCancellation(error) {
                return
            }
            let message = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
            validationMessage = message
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: message,
                tint: Theme.accentHeart
            )
        }
    }
}

// MARK: - Small Reusable Editor Subviews

private struct CareCategorySelectorGrid: View {
    @Binding var selected: PetCareCategory
    let isChinese: Bool
    let isDisabled: Bool
    let onSelect: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(PetCareCategory.allCases) { category in
                    let isSelected = selected == category
                    Button {
                        selected = category
                        onSelect()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: category.sfSymbol)
                                .font(.system(size: 13, weight: .semibold))
                            Text(category.label(isChinese: isChinese))
                                .font(Theme.Typography.label)
                        }
                        .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(
                            isSelected ? Theme.action : Theme.pillUnselected,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                    .disabled(isDisabled)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct PetCareEditorErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.sm) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accentHeart)
                .padding(.top, 1)

            Text(message)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.accentHeart)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.accentHeart.opacity(0.10),
            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        )
    }
}
