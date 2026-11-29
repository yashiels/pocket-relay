import SwiftUI

struct OnboardingAgentPromptPage: View {
    let pasteLink: () -> Void
    let signInManually: () -> Void
    @State private var isCopied = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    Text("Connect with your agent")
                        .font(AppFont.title2(weight: .bold))
                        .foregroundStyle(.white)
                    Text("Copy this prompt to your running Hermes agent. It will reply with a Pocket Relay connect link.")
                        .font(AppFont.subheadline())
                        .foregroundStyle(.white.opacity(0.7))
                }
                .multilineTextAlignment(.center)
                OnboardingAgentPromptCard(
                    prompt: OnboardingFlowPolicy.setupPrompt,
                    isCopied: isCopied,
                    onCopy: { isCopied = true }
                )
                Button("Paste connect link", action: pasteLink)
                    .buttonStyle(OnboardingPrimaryButtonStyle())
                Text("Or tap the link on this device, or scan its QR with the camera.")
                    .font(AppFont.footnote())
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                Button("Sign in manually", action: signInManually)
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(.white)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}
