import SwiftUI

struct LoginView: View {
    let session: SessionModel
    let router: Router

    @State private var login = ""
    @State private var password = ""
    @State private var error: String?
    @State private var isSubmitting = false
    @FocusState private var focus: Field?

    private enum Field { case login, password }
    private typealias ID = AccessibilityID.Login

    var body: some View {
        Form {
            LinkRefusedSection(router: router)
            Section {
                Text("Курьер")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(ID.title)
                if let notice = session.notice {
                    Label(notice, systemImage: "info.circle")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(ID.notice)
                }
                if !router.path.isEmpty {
                    Text("После входа откроется заказ")
                        .accessibilityIdentifier(ID.link)
                }
            }
            .listRowSeparator(.hidden)

            Section {
                TextField("Логин", text: $login)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .login)
                    .onSubmit { focus = .password }
                    .accessibilityIdentifier(ID.login)
                SecureField("Пароль", text: $password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .focused($focus, equals: .password)
                    .onSubmit(submit)
                    .accessibilityIdentifier(ID.password)
            }
            .disabled(isSubmitting)

            Section {
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(ID.error)
                }
                if isSubmitting {
                    ProgressView("Входим…")
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier(ID.progress)
                } else {
                    Button("Войти", action: submit)
                        .frame(maxWidth: .infinity)
                        .disabled(!canSubmit)
                        .accessibilityIdentifier(ID.submit)
                }
            } footer: {
                VStack(alignment: .leading) {
                    Text("Сервер: \(session.api.baseURL.absoluteString)")
                        .accessibilityIdentifier(ID.server)
                    Text("Версия \(Bundle.main.shortVersion) (\(Bundle.main.buildNumber))")
                        .accessibilityIdentifier(ID.version)
                }
                .padding(.top)
            }
        }
    }

    private var canSubmit: Bool { !login.isEmpty && !password.isEmpty && !isSubmitting }

    private func submit() {
        guard canSubmit else { return }
        isSubmitting = true
        error = nil
        focus = nil
        Task {
            defer { isSubmitting = false }
            do {
                try await session.logIn(login, password: password)
            } catch let failure as APIError {
                error = failure.message
            } catch {
                self.error = APIError.badResponse.message
            }
        }
    }
}

private extension Bundle {
    var shortVersion: String { string("CFBundleShortVersionString") }
    var buildNumber: String { string("CFBundleVersion") }

    func string(_ key: String) -> String {
        object(forInfoDictionaryKey: key) as? String ?? "?"
    }
}
