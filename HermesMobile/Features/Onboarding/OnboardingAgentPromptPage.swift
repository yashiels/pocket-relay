import SwiftUI

struct OnboardingAgentPromptPage: View {
    let pasteLink: () -> Void
    let signInManually: () -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    Text("Pair your host")
                        .font(AppFont.title2(weight: .bold))
                        .foregroundStyle(.white)
                    Text("Open the pairing page on your Hermes host. Scan its QR code with the system camera, or paste its pair link here.")
                        .font(AppFont.subheadline())
                        .foregroundStyle(.white.opacity(0.7))
                }
                .multilineTextAlignment(.center)
                Button("Paste pair link", action: pasteLink)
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
