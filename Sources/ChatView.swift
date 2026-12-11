import SwiftUI

struct ChatView: View {
    @EnvironmentObject var store: ChatStore
    @EnvironmentObject var settings: AppSettings
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !settings.mailConfigured {
                    Text("尚未完成信箱設定：請到「設定」填 iCloud 信箱、App 專用密碼與七億的信箱，聊天才能送出。")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .padding(8)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(store.messages) { msg in
                                HStack {
                                    if msg.isMine { Spacer(minLength: 40) }
                                    VStack(alignment: msg.isMine ? .trailing : .leading, spacing: 2) {
                                        Text(msg.text)
                                            .padding(10)
                                            .background(msg.isMine ? Color.accentColor : Color.secondary.opacity(0.18))
                                            .foregroundStyle(msg.isMine ? .white : .primary)
                                            .clipShape(RoundedRectangle(cornerRadius: 14))
                                        Text("\(msg.date.formatted(date: .omitted, time: .shortened)) \(msg.status)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if !msg.isMine { Spacer(minLength: 40) }
                                }
                                .id(msg.id)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: store.messages.count) {
                        if let last = store.messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
                Divider()
                HStack(spacing: 8) {
                    TextField("傳訊息給七億…", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        let text = draft
                        draft = ""
                        Task { await store.send(text) }
                    } label: {
                        Image(systemName: "paperplane.fill")
                    }
                    .disabled(store.isSending || draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(10)
            }
            .navigationTitle("與七億聊天")
            .toolbar {
                Button {
                    Task { await store.refresh() }
                } label: {
                    if store.isRefreshing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .alert("發生錯誤", isPresented: .constant(store.lastError != nil)) {
                Button("好") { store.lastError = nil }
            } message: {
                Text(store.lastError ?? "")
            }
            .task { await store.refresh() }
        }
    }
}
