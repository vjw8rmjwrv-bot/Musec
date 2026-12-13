import SwiftUI

struct SlideBlurIn: ViewModifier {
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .offset(x: shown ? 0 : -220)
            .blur(radius: shown ? 0 : 14)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.65)) { shown = true } }
    }
}
extension View { func slideBlurIn() -> some View { modifier(SlideBlurIn()) } }

struct GreetingView: View {
    var onDone: (String) -> Void
    @State private var name = ""
    @State private var greeting: String?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let greeting {
                Text(greeting)
                    .font(.system(size: 34, weight: .bold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .slideBlurIn()
                    .id("greeting")
            } else {
                VStack(spacing: 22) {
                    Text("What is your name?").font(.system(size: 30, weight: .bold))
                    TextField("Name", text: $name)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(submit)
                        .padding(14)
                        .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(.horizontal, 28)
                .slideBlurIn()
                .id("ask")
                .onAppear { focused = true }
            }
        }
    }

    private func submit() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        focused = false
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "Morning" : (h < 18 ? "Afternoon" : "Evening")
        greeting = "\(part), \(n)"
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            onDone(n)
        }
    }
}
