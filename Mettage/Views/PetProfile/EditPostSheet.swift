import SwiftUI

private final class EditPostTextDraft {
    var content: String
    var locationTag: String

    init(content: String = "", locationTag: String = "") {
        self.content = content
        self.locationTag = locationTag
    }
}

private struct EditPostContentSection: View {
    let draft: EditPostTextDraft
    let headerTitle: String
    let locationPlaceholder: String

    @State private var content: String
    @State private var locationTag: String

    init(draft: EditPostTextDraft, headerTitle: String, locationPlaceholder: String) {
        self.draft = draft
        self.headerTitle = headerTitle
        self.locationPlaceholder = locationPlaceholder
        _content = State(initialValue: draft.content)
        _locationTag = State(initialValue: draft.locationTag)
    }

    var body: some View {
        Section {
            TextEditor(text: $content)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .frame(minHeight: 110)
                .scrollContentBackground(.hidden)
                .onChange(of: content) { _, newValue in
                    draft.content = newValue
                }

            TextField(locationPlaceholder, text: $locationTag)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .onChange(of: locationTag) { _, newValue in
                    draft.locationTag = newValue
                }
        } header: {
            Text(headerTitle)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.inkSecondary)
        }
        .listRowBackground(Theme.card)
    }
}

struct EditPostSheet: View {
    let post: Post
    let session: AppSession
    let repo: DataRepository

    @Environment(\.dismiss) private var dismiss
    @State private var textDraft: EditPostTextDraft
    @State private var visibility: PostVisibility
    @State private var linkedPetIds: Set<UUID>

    init(post: Post, session: AppSession, repo: DataRepository) {
        self.post = post
        self.session = session
        self.repo = repo
        _textDraft = State(initialValue: EditPostTextDraft(content: post.content, locationTag: post.locationTag))
        _visibility = State(initialValue: post.visibility)
        _linkedPetIds = State(initialValue: Set(post.linkedPetIds))
    }

    var body: some View {
        let myPets = session.myPets(in: repo)

        NavigationStack {
            Form {
                EditPostContentSection(
                    draft: textDraft,
                    headerTitle: session.t("记录内容", "Content"),
                    locationPlaceholder: session.t("地点标签", "Location")
                )

                Section {
                    Picker(session.t("可见范围", "Visibility"), selection: $visibility) {
                        ForEach(PostVisibility.allCases) { vis in
                            Label(vis.displayName(isChinese: session.isChinese), systemImage: vis.symbolName)
                                .tag(vis)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(session.t("可见范围", "Visibility"))
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .listRowBackground(Theme.card)

                if !myPets.isEmpty {
                    Section {
                        ForEach(myPets, id: \.id) { pet in
                            let isLinked = linkedPetIds.contains(pet.id)
                            Button {
                                session.hapticSelectionCount &+= 1
                                if isLinked {
                                    linkedPetIds.remove(pet.id)
                                } else {
                                    linkedPetIds.insert(pet.id)
                                }
                            } label: {
                                HStack(spacing: Theme.Spacing.md) {
                                    PetAvatarView(pet: pet, size: 28)
                                    Text(pet.nickname)
                                        .font(Theme.Typography.body)
                                        .foregroundStyle(Theme.inkPrimary)
                                    Spacer()
                                    Image(systemName: isLinked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isLinked ? Theme.action : Theme.inkTertiary)
                                }
                            }
                        }
                    } header: {
                        Text(session.t("关联的宠物时间线", "Linked Pet Timelines"))
                            .font(Theme.Typography.metaSemibold)
                            .foregroundStyle(Theme.inkSecondary)
                    } footer: {
                        Text(session.t("取消勾选即可解除该条记录与对应宠物的历史关联关系。", "Uncheck a pet to remove this post from its timeline."))
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    .listRowBackground(Theme.card)
                }

                Section {
                    Button(role: .destructive) {
                        repo.deletePost(post)
                        session.notifyPostsChanged()
                        dismiss()
                    } label: {
                        Label(session.t("彻底删除这条记录", "Delete Post Permanently"), systemImage: "trash")
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.accentHeart)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(session.t("编辑记录", "Edit Post"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.canvas, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(session.t("保存", "Save")) {
                        repo.updatePost(
                            post,
                            content: textDraft.content,
                            visibility: visibility,
                            linkedPetIds: Array(linkedPetIds),
                            locationTag: textDraft.locationTag
                        )
                        session.notifyPostsChanged()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.action)
                }
            }
        }
        .tint(Theme.action)
    }
}
