import SwiftUI
import WebKit

struct MacWebView: UIViewRepresentable {
  let url: URL
  @Binding var error: String
  final class Coordinator: NSObject, WKNavigationDelegate {
    let report: (String) -> Void
    init(report: @escaping (String) -> Void) { self.report = report }
    func webView(
      _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
      withError error: Error
    ) {
      report(error.localizedDescription)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
      report(error.localizedDescription)
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator { error = $0 } }
  func makeUIView(context: Context) -> WKWebView {
    let view = WKWebView()
    view.navigationDelegate = context.coordinator
    view.load(URLRequest(url: url))
    return view
  }
  func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct PhoneDesktop: View {
  @AppStorage("DeskLink.desktopHost") var hostname = ""
  @State private var address: URL?
  @State private var error = ""
  var body: some View {
    NavigationStack {
      if let address {
        VStack {
          if error.isEmpty {
            MacWebView(url: address, error: $error)
          } else {
            Text(error).padding()
            Button("Retry connection") { error = "" }
          }
        }
        .navigationTitle("Mac desktop").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Change Mac") { self.address = nil } }
      } else {
        Form {
          Section {
            TextField("Mac name or DeskLink HTTPS address", text: $hostname)
              .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            Button("Open desktop") {
              var name = hostname.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
              if let url = URL(string: name), url.scheme == "https", let host = url.host {
                name = host
              }
              if !name.hasSuffix(".local") { name += ".local" }
              guard
                name.range(
                  of: #"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.local$"#, options: .regularExpression
                ) != nil
              else {
                error = "Enter the local Mac name shown under Start sharing."
                return
              }
              hostname = name
              error = ""
              address = URL(string: "https://" + name + ":49271")
            }
          } header: {
            Text("Mac desktop")
          } footer: {
            Text(
              "Start sharing in DeskLink on your Mac and install its certificate on this iPhone before opening the desktop."
            )
          }
          if !error.isEmpty { Text(error) }
        }.navigationTitle("DeskLink")
      }
    }
  }
}

// Create the central during app launch, including a background Core Bluetooth restoration.
final class PhoneDelegate: NSObject, UIApplicationDelegate {
  let presence = PhonePresence()
}
@main struct DeskLinkPhone: App {
  @UIApplicationDelegateAdaptor(PhoneDelegate.self) private var delegate
  var body: some Scene {
    WindowGroup { PhoneHome(presence: delegate.presence) }
  }
}
private struct PhoneHome: View {
  @ObservedObject var presence: PhonePresence
  @State private var code = ""
  @State private var selected = 0
  @Environment(\.scenePhase) private var scenePhase
  var body: some View {
    TabView(selection: $selected) {
      NavigationStack {
        Form {
          Section {
            Text(presence.status)
            if presence.configured {
              Button("Forget this Mac", role: .destructive) { presence.forget() }
            }
          } header: {
            Text("Walk-away lock")
          } footer: {
            Text(
              "Your Mac locks when you leave and wakes its display when you return. Touch ID on the Mac finishes unlocking."
            )
          }
          if !presence.configured || !code.isEmpty {
            Section {
              SecureField("Pairing code", text: $code)
                .font(.system(.body, design: .monospaced)).textInputAutocapitalization(.never)
                .autocorrectionDisabled()
              Button(presence.configured ? "Replace paired Mac" : "Pair this Mac") {
                if presence.pair(code) { code = "" }
              }.disabled(code.isEmpty)
            } header: {
              Text("Pair with your Mac")
            } footer: {
              Text(
                "In DeskLink on your Mac, open Walk-away lock and choose Pair iPhone. Scan the QR with the iPhone Camera or paste the code here."
              )
            }
          }
        }.navigationTitle("DeskLink")
      }.tabItem { Label("Walk-away lock", systemImage: "lock") }.tag(0)
      PhoneDesktop().tabItem { Label("Desktop", systemImage: "desktopcomputer") }.tag(1)
    }
    .onOpenURL { url in
      guard url.scheme == "desklink", url.host == "pair", url.pathComponents.count == 2,
        let identity = PresenceLink(code: url.lastPathComponent)
      else { return }
      selected = 0
      code = identity.code
    }
    .onChange(of: scenePhase) { phase in if phase == .active { presence.resume() } }
  }
}
