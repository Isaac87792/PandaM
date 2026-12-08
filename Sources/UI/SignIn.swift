//
//  SignIn.swift
//  PandaM
//
//  The sign-in window (mockup signin-v1): opens only when there is no saved
//  sign-in or Pandora refuses it. Signing in goes through AuthController, so
//  the password is stored in the keychain exactly as before.
//

import AppKit
import SwiftUI

struct SignInView: View {
  @ObservedObject var model: PlayerModel
  let signIn: (String, String) -> Void
  let openNetworkSettings: () -> Void

  @State private var email = UserDefaults.standard.string(forKey: "pandora.username") ?? ""
  @State private var password = ""
  @State private var reveal = false
  @State private var working = false
  @FocusState private var focus: Field?
  enum Field { case email, password }

  private var canSignIn: Bool {
    !working && email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
      && !password.isEmpty
  }

  private var errorMessage: String? {
    if case .signInNeeded(let message) = model.status { return message }
    return nil
  }

  private var unreachable: String? {
    if case .error(let message) = model.status { return message }
    return nil
  }

  var body: some View {
    Group {
      if let message = unreachable {
        unreachableView(message)
      } else {
        form
      }
    }
    .padding(.horizontal, 26).padding(.top, 30).padding(.bottom, 20)
    .frame(width: 340)
  }

  /// Mockup signin-v1, state 3: a saved sign-in can't get through.
  private func unreachableView(_ message: String) -> some View {
    VStack(spacing: 0) {
      ProgressView().controlSize(.regular).padding(.top, 8).padding(.bottom, 14)
      Text("Can't reach Pandora").font(.system(size: 16, weight: .semibold))
      Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
        .multilineTextAlignment(.center).padding(.top, 4)
      Text("PandaM keeps trying on its own.").font(.system(size: 11)).foregroundStyle(.tertiary)
        .padding(.top, 4).padding(.bottom, 14)
      Button { model.retry() } label: {
        Text("Try again").fontWeight(.semibold).frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent).controlSize(.large)
      .keyboardShortcut(.defaultAction)
      HStack {
        Button("Network settings…", action: openNetworkSettings)
        Spacer()
        Button("Quit") { NSApp.terminate(nil) }
      }
      .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(PM.accent).padding(.top, 12)
    }
  }

  private var form: some View {
    VStack(spacing: 0) {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(LinearGradient(colors: [PM.accent, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay(Image(systemName: "music.note").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white))
        .frame(width: 54, height: 54)
        .padding(.bottom, 10)
      Text("Sign in to Pandora").font(.system(size: 16, weight: .semibold))
      Text("Use the email and password of your Pandora account.")
        .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .padding(.top, 2).padding(.bottom, 14)

      VStack(alignment: .leading, spacing: 3) {
        Text("Email").font(.system(size: 11)).foregroundStyle(.secondary)
        TextField("name@example.com", text: $email)
          .textFieldStyle(.roundedBorder).textContentType(.username)
          .focused($focus, equals: .email)
      }
      .padding(.bottom, 9)

      VStack(alignment: .leading, spacing: 3) {
        Text("Password").font(.system(size: 11)).foregroundStyle(.secondary)
        HStack(spacing: 6) {
          Group {
            if reveal {
              TextField("Password", text: $password)
            } else {
              SecureField("Password", text: $password)
            }
          }
          .textFieldStyle(.roundedBorder).textContentType(.password)
          .focused($focus, equals: .password)
          .onSubmit(submit)
          Button(reveal ? "Hide" : "Show") { reveal.toggle() }
            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
        }
      }

      if let message = errorMessage, !working {
        Text(message).font(.system(size: 12)).foregroundStyle(PM.dislike)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
      }

      Button(action: submit) {
        HStack(spacing: 6) {
          if working { ProgressView().controlSize(.small) }
          Text(working ? "Signing in…" : "Sign in").fontWeight(.semibold)
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent).controlSize(.large)
      .keyboardShortcut(.defaultAction)
      .disabled(!canSignIn)
      .padding(.top, 10)

      Text("Your password is kept in your Mac's keychain.")
        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 12)

      HStack {
        Button("Network settings…", action: openNetworkSettings)
        Spacer()
        Button("Quit") { NSApp.terminate(nil) }
      }
      .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(PM.accent).padding(.top, 10)
    }
    .disabled(working)
    .onAppear { focus = email.isEmpty ? .email : .password }
    .onChange(of: model.status) { status in
      // A refusal or success ends the attempt.
      if case .signInNeeded = status { working = false; password = "" ; focus = .password }
      if status == .ready { working = false }
      if case .error = status { working = false }
    }
  }

  private func submit() {
    guard canSignIn else { return }
    working = true
    signIn(email.trimmingCharacters(in: .whitespaces), password)
  }
}

final class SignInWindow: NSWindow {
  init(rootView: some View) {
    super.init(contentRect: NSRect(x: 0, y: 0, width: 340, height: 420),
               styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
               backing: .buffered, defer: false)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    title = "Sign in to Pandora"
    isMovableByWindowBackground = true
    isReleasedWhenClosed = false
    standardWindowButton(.zoomButton)?.isHidden = true
    let host = NSHostingView(rootView: rootView)
    contentView = host
    setContentSize(host.fittingSize)
    center()
  }
}
