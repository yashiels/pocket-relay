import SwiftUI

struct OnboardingView: View {
    static let bottomFadeHeight: CGFloat = 50

    @Bindable var authManager: AuthManager
    private let savedServer: URL?
    @State private var isAddingServer: Bool
    @State private var isShowingSetup = false
    @State private var currentPage = 0
    let pasteLink: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(authManager: AuthManager, savedServer: URL? = nil, pasteLink: @escaping () -> Void = {}) {
        self.pasteLink = pasteLink
        self.authManager = authManager
        self.savedServer = savedServer
        _isAddingServer = State(initialValue: savedServer != nil)
    }

    var body: some View {
        NavigationStack {
            OnboardingWelcomePage(addServer: { isAddingServer = true }, setUp: { isShowingSetup = true })
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: $isShowingSetup) { setupPages }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $isAddingServer) {
            AddServerView(authManager: authManager, entry: .onboarding, savedServer: savedServer)
        }
    }

    private var setupPages: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                TabView(selection: $currentPage) {
                    OnboardingAgentPromptPage(
                        pasteLink: pasteLink,
                        signInManually: { isAddingServer = true }
                    )
                    .tag(OnboardingFlowPolicy.agentPromptPageIndex)

                    OnboardingTailscalePage()
                        .tag(OnboardingFlowPolicy.agentPromptPageIndex + 1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                if currentPage == OnboardingFlowPolicy.agentPromptPageIndex {
                    OnboardingPageIndicator(pageCount: OnboardingFlowPolicy.setupPageCount, currentPage: currentPage)
                        .padding(.bottom, 12)
                } else {
                    bottomBar
                }
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 16) {
            OnboardingPageIndicator(
                pageCount: OnboardingFlowPolicy.setupPageCount,
                currentPage: currentPage
            )

            Button(action: advance) {
                Text("Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())

            Button("Sign in manually") {
                isAddingServer = true
            }
            .font(AppFont.footnote(weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
            .buttonStyle(.plain)
            .accessibilityHint("Skips setup and opens the connect screen.")
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.6), .black],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: Self.bottomFadeHeight)
            .offset(y: -Self.bottomFadeHeight)
            .allowsHitTesting(false),
            alignment: .top
        )
    }

    private func advance() {
        guard let next = OnboardingFlowPolicy.page(after: currentPage) else {
            isAddingServer = true
            return
        }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            currentPage = next
        }
    }
}

#Preview {
    OnboardingView(authManager: AuthManager())
}
