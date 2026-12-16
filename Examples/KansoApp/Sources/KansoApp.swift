import Foundation
import OSLog
import Observation
import SwiftUI

enum KansoColor {
    static let background = Color(red: 0.055, green: 0.055, blue: 0.059)
    static let surface = Color(red: 0.105, green: 0.105, blue: 0.115)
    static let border = Color(red: 0.22, green: 0.22, blue: 0.24)
    static let ink = Color(red: 0.957, green: 0.945, blue: 0.918)
    static let muted = Color(red: 0.56, green: 0.55, blue: 0.54)
    static let accent = Color(red: 0.91, green: 0.416, blue: 0.259)
    static let sage = Color(red: 0.455, green: 0.588, blue: 0.467)
}

struct KansoPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(KansoColor.background)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(KansoColor.ink, in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.85 : 1.0)
    }
}

struct KansoSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(KansoColor.ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(KansoColor.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(KansoColor.border, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.85 : 1.0)
    }
}

enum KansoScreen: String {
    case welcome
    case signin
    case studio
}

enum KansoTab: Int, CaseIterable {
    case focus = 0
    case notes = 1
    case profile = 2

    var title: String {
        switch self {
        case .focus: "Focus"
        case .notes: "Notes"
        case .profile: "Profile"
        }
    }

    var iconName: String {
        switch self {
        case .focus: "TabFocus"
        case .notes: "TabNotes"
        case .profile: "TabProfile"
        }
    }
}

@Observable
final class KansoStore {
    struct FocusBlock: Identifiable {
        let id: String
        var title: String
        var duration: String
        var completed: Bool
    }

    struct StudioNote: Identifiable {
        let id: String
        var title: String
        var preview: String
        var tag: String
    }

    private let logger = Logger(subsystem: "dev.piki.kanso", category: "studio")

    var screen: KansoScreen
    var activeTab: KansoTab = .focus
    var email: String = ""
    var password: String = ""
    var handle: String = "@sora"
    var draftTask: String = ""
    var focusModeEnabled: Bool = true
    var blocks: [FocusBlock] = [
        FocusBlock(id: "b1", title: "Ship Linux CI test runner", duration: "45m", completed: true),
        FocusBlock(id: "b2", title: "Refine Duo foldable layout", duration: "30m", completed: true),
        FocusBlock(id: "b3", title: "Audit accessibility tree refs", duration: "25m", completed: false),
        FocusBlock(id: "b4", title: "Draft release notes", duration: "20m", completed: false),
    ]
    var notes: [StudioNote] = [
        StudioNote(
            id: "n1",
            title: "Typography Scale",
            preview: "Use generous line-height and warm ivory ink on matte charcoal.",
            tag: "Design"
        ),
        StudioNote(
            id: "n2",
            title: "Foldable Breakpoints",
            preview: "Expand side-by-side panels when width crosses 640pt on Duo Inside.",
            tag: "Layout"
        ),
        StudioNote(
            id: "n3",
            title: "Offline Sync Checklist",
            preview: "Queue mutations locally and flush automatically when NWPathMonitor recovers.",
            tag: "Sync"
        ),
    ]

    init() {
        let envScreen = ProcessInfo.processInfo.environment["KANSO_START_SCREEN"]?.lowercased()
        if let envScreen, let parsed = KansoScreen(rawValue: envScreen) {
            self.screen = parsed
        } else {
            self.screen = .welcome
        }
        logger.info("Kanso initialized on screen=\(self.screen.rawValue)")
    }

    var completedCount: Int {
        blocks.filter(\.completed).count
    }

    func goToSignIn() {
        logger.info("Navigating to sign-in")
        screen = .signin
    }

    func completeSignIn() {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if let prefix = trimmed.split(separator: "@").first, !prefix.isEmpty {
            handle = "@\(prefix)"
        }
        logger.info("Signed in as \(self.handle)")
        screen = .studio
    }

    func toggleBlock(_ id: String) {
        if let idx = blocks.firstIndex(where: { $0.id == id }) {
            blocks[idx].completed.toggle()
            logger.info("Toggled focus block \(id) -> \(self.blocks[idx].completed)")
        }
    }

    func addBlock() {
        let title = draftTask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        blocks.append(FocusBlock(id: UUID().uuidString, title: title, duration: "25m", completed: false))
        draftTask = ""
        logger.info("Added focus block '\(title)'")
    }
}

@main
struct KansoApp: App {
    @State private var store = KansoStore()

    var body: some Scene {
        WindowGroup {
            ZStack {
                KansoColor.background.ignoresSafeArea()
                switch store.screen {
                case .welcome:
                    WelcomeView(store: store)
                case .signin:
                    SignInView(store: store)
                case .studio:
                    StudioShellView(store: store)
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}

struct WelcomeView: View {
    let store: KansoStore

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 20) {
                Image("KansoMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 68, height: 68)

                VStack(spacing: 10) {
                    Text("Welcome to Kanso")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(KansoColor.ink)
                        .multilineTextAlignment(.center)

                    Text("Calm daily focus, studio notes, and offline-first workflows — built in pure SwiftUI.")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(KansoColor.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }

                HStack(spacing: 12) {
                    MetricPill(value: "4", label: "Focus Blocks")
                    MetricPill(value: "95%", label: "Deep Work")
                    MetricPill(value: "0ms", label: "Local First")
                }
                .padding(.top, 8)
            }

            Spacer()

            VStack(spacing: 12) {
                Button("Get Started") {
                    store.goToSignIn()
                }
                .buttonStyle(KansoPrimaryButtonStyle())
                .accessibilityIdentifier("welcome-continue-btn")

                Button("Open Studio Preview") {
                    store.screen = .studio
                }
                .buttonStyle(KansoSecondaryButtonStyle())
                .accessibilityIdentifier("welcome-preview-btn")
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
    }
}

struct MetricPill: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(KansoColor.ink)
            Text(label)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(KansoColor.muted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(KansoColor.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(KansoColor.border, lineWidth: 1)
        )
    }
}

struct SignInView: View {
    @Bindable var store: KansoStore

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Button("Back") {
                    store.screen = .welcome
                }
                .foregroundStyle(KansoColor.muted)
                .accessibilityIdentifier("signin-back-btn")

                Spacer()

                Text("Sign in")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(KansoColor.ink)

                Spacer()

                Text("    ")
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 6) {
                Text("Continue to your studio")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(KansoColor.ink)
                Text("Sync focus blocks and notes across devices.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(KansoColor.muted)
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 8) {
                Text("Email")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(KansoColor.muted)
                TextField("you@studio.dev", text: $store.email)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("email-field")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Password")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(KansoColor.muted)
                SecureField("Enter your password", text: $store.password)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("password-field")
            }

            HStack {
                Spacer()
                Text("Forgot password?")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(KansoColor.muted)
            }

            Button("Sign in") {
                store.completeSignIn()
            }
            .buttonStyle(KansoPrimaryButtonStyle())
            .accessibilityIdentifier("signin-submit-btn")

            HStack(spacing: 12) {
                Rectangle().fill(KansoColor.border).frame(height: 1)
                Text("or")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(KansoColor.muted)
                Rectangle().fill(KansoColor.border).frame(height: 1)
            }

            Button("Continue with Passkey") {
                store.completeSignIn()
            }
            .buttonStyle(KansoSecondaryButtonStyle())
            .accessibilityIdentifier("signin-passkey-btn")

            Spacer()

            HStack {
                Spacer()
                Text("New to Kanso? Create an account")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(KansoColor.muted)
                Spacer()
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 24)
    }
}

struct StudioShellView: View {
    @Bindable var store: KansoStore

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch store.activeTab {
                case .focus:
                    FocusTabView(store: store)
                case .notes:
                    NotesTabView(store: store)
                case .profile:
                    ProfileTabView(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Floating dark pill tab bar with custom template SVG icons
            HStack(spacing: 8) {
                ForEach(KansoTab.allCases, id: \.rawValue) { tab in
                    let isSelected = store.activeTab == tab
                    Button {
                        store.activeTab = tab
                    } label: {
                        HStack(spacing: 6) {
                            Image(tab.iconName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 20, height: 20)
                                .foregroundStyle(isSelected ? KansoColor.background : KansoColor.ink)
                            if isSelected {
                                Text(tab.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(KansoColor.background)
                            }
                        }
                        .padding(.horizontal, isSelected ? 16 : 14)
                        .padding(.vertical, 10)
                        .background(
                            isSelected ? KansoColor.ink : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tab-\(tab.title.lowercased())")
                }
            }
            .padding(6)
            .background(KansoColor.surface, in: Capsule())
            .overlay(Capsule().stroke(KansoColor.border, lineWidth: 1))
            .padding(.bottom, 16)
        }
    }
}

struct FocusTabView: View {
    @Bindable var store: KansoStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Today's Focus")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(KansoColor.ink)
                    Text("\(store.completedCount) of \(store.blocks.count) sessions completed")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(KansoColor.muted)
                }
                Spacer()
                Image("KansoMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
            }

            HStack(spacing: 10) {
                TextField("Add a focus session...", text: $store.draftTask)
                    .accessibilityIdentifier("focus-input")
                Button("Add") {
                    store.addBlock()
                }
                .buttonStyle(.borderedProminent)
                .tint(KansoColor.accent)
                .accessibilityIdentifier("focus-add-btn")
            }

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(store.blocks) { block in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(block.title)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(block.completed ? KansoColor.muted : KansoColor.ink)
                                Text(block.duration)
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(KansoColor.muted)
                            }
                            Spacer()
                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { block.completed },
                                    set: { _ in store.toggleBlock(block.id) }
                                )
                            )
                            .accessibilityIdentifier("block-toggle-\(block.id)")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(KansoColor.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(KansoColor.border, lineWidth: 1)
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }
}

struct NotesTabView: View {
    let store: KansoStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Studio Notes")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(KansoColor.ink)

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(store.notes) { note in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(note.title)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(KansoColor.ink)
                                Spacer()
                                Text(note.tag)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(KansoColor.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(KansoColor.background, in: Capsule())
                            }
                            Text(note.preview)
                                .font(.system(size: 14, weight: .regular))
                                .foregroundStyle(KansoColor.muted)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(KansoColor.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(KansoColor.border, lineWidth: 1)
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }
}

struct ProfileTabView: View {
    @Bindable var store: KansoStore

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 10) {
                Image("KansoMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                Text(store.handle)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(KansoColor.ink)
                Text("Studio Member · Local Sandbox")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(KansoColor.muted)
            }
            .padding(.top, 24)

            HStack(spacing: 12) {
                MetricPill(value: "\(store.completedCount)", label: "Done Today")
                MetricPill(value: "\(store.notes.count)", label: "Notes")
                MetricPill(value: "12d", label: "Streak")
            }

            VStack(spacing: 12) {
                Toggle("Deep Focus Mode", isOn: $store.focusModeEnabled)
                    .padding(14)
                    .background(KansoColor.surface, in: RoundedRectangle(cornerRadius: 12))

                Button("Sign Out") {
                    store.screen = .welcome
                }
                .buttonStyle(KansoSecondaryButtonStyle())
                .accessibilityIdentifier("profile-signout-btn")
            }
            .padding(.horizontal, 24)

            Spacer()
        }
    }
}
