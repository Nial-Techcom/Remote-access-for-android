import SwiftUI

@main
struct NialClientApp: App {
    @StateObject private var engine = Engine()

    var body: some Scene {
        WindowGroup {
            ContentView(engine: engine)
                .task { if engine.paired { engine.start() } }
        }
    }
}

struct ContentView: View {
    @ObservedObject var engine: Engine
    @State private var server = ""
    @State private var code = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationView {
            Form {
                if engine.paired {
                    Section("Journal") {
                        ForEach(Array(engine.log.enumerated()), id: \.offset) { _, l in Text(l).font(.system(size: 11, design: .monospaced)) }
                    }
                    Section("Connexion") {
                        Text(engine.status)
                        Button(engine.running ? "Arrêter la connexion" : "Démarrer la connexion") {
                            engine.running ? engine.stop() : engine.start()
                        }
                    }
                    Section {
                        Button("Oublier ce serveur", role: .destructive) { engine.forget() }
                    } footer: {
                        Text("Efface la clé et les téléchargements de cet appareil. Pensez aussi à le révoquer dans le Controller.")
                    }
                } else {
                    Section("Association") {
                        TextField("https://nial.exemple.fr ou http://192.168.1.129:8080", text: $server)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        TextField("Code d'association", text: $code)
                            .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        Button(busy ? "Association…" : "Associer cet appareil") {
                            busy = true; error = nil
                            Task {
                                do { try await engine.pair(serverURL: server, code: code) } catch { self.error = error.localizedDescription }
                                busy = false
                            }
                        }
                        .disabled(busy || code.count < 6)
                        if let e = error { Text(e).foregroundColor(.red) }
                    }
                    Section {
                        Text("Dans le Controller, créez un code d'association, puis saisissez l'adresse du serveur et le code ici.")
                    }
                }
            }
            .navigationTitle("NIAL Client")
        }
        .navigationViewStyle(.stack)
    }
}
