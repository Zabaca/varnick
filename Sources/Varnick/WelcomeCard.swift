import SwiftUI
import VarnickPeer

/// The welcome card of a first launch, under a bare search field in place of the session list (`LauncherModel.showsWelcome`; the words and the first-run decision are
/// `FirstRun`'s, checked by `make check-first-run`): what Varnick is in two short lines and four things to try, each a button that does it. One click on Got it ends the card for
/// good; the status menu's Welcome to Varnick brings it back. Its height is `LauncherModel.welcomeHeight`, which the frame below holds the content to.
struct WelcomeCard: View {
    @ObservedObject var model: LauncherModel

    private static let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(FirstRun.welcomeTitle).font(.system(size: 15, weight: .semibold))
            VStack(alignment: .leading, spacing: 2) {
                ForEach(FirstRun.welcomeLines, id: \.self) { line in
                    Text(line).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            .padding(.top, 4)
            LazyVGrid(columns: Self.columns, spacing: 8) {
                ForEach(FirstRun.WelcomeStep.allCases, id: \.self) { step in
                    Button { model.runWelcomeStep(step) } label: { tile(step) }
                        .buttonStyle(.plain)
                        .disabled(model.welcomeBusy)
                }
            }
            .padding(.top, 12)
            Spacer(minLength: 8)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if let note = model.welcomeNote {
                        Text(note).foregroundStyle(Theme.caution)
                    } else {
                        Text(model.firstRunHint)
                    }
                    Text(FirstRun.welcomeAgain).foregroundStyle(.secondary)
                }
                .font(.system(size: 11.5))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Button(FirstRun.welcomeDismiss) { model.dismissWelcome() }
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: LauncherModel.welcomeHeight, alignment: .top)
    }

    private func tile(_ step: FirstRun.WelcomeStep) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol(step))
                .font(.system(size: 15))
                .foregroundStyle(color(step))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(step.note).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .frame(maxWidth: .infinity)
        .background(Theme.tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
    }

    private func symbol(_ step: FirstRun.WelcomeStep) -> String {
        switch step {
        case .claude: Theme.sourceSymbol("claude")
        case .split: "rectangle.split.2x1"
        case .board: "rectangle.split.3x1"
        case .scratch: "pencil.and.scribble"
        }
    }

    private func color(_ step: FirstRun.WelcomeStep) -> Color {
        switch step {
        case .claude: Theme.sourceColor("claude")
        case .split: Theme.sourceColor("terminal")
        case .board: Theme.sourceColor("transcript")
        case .scratch: Theme.sourceColor("app")
        }
    }
}
