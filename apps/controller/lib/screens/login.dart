import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';

class LoginScreen extends StatefulWidget {
  final Api api;
  const LoginScreen({super.key, required this.api});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final server = TextEditingController(text: widget.api.baseUrl ?? '');
  final user = TextEditingController();
  final pass = TextEditingController();
  bool busy = false;
  bool hidden = true;
  String? error;

  @override
  void dispose() {
    server.dispose();
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.login(server.text, user.text.trim(), pass.text);
    } catch (e) {
      if (mounted) setState(() => error = e is ApiException ? e.message : "Serveur injoignable. Vérifiez l'adresse et le réseau.");
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: AutofillGroup(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Align(alignment: Alignment.centerLeft, child: Icon(Icons.speaker_group_rounded, size: 52, color: Nial.accent)),
                  const SizedBox(height: 20),
                  Text('NIAL Control', style: t.headlineMedium),
                  const SizedBox(height: 6),
                  const Text('Connectez-vous à votre serveur pour piloter vos téléphones.', style: TextStyle(color: Nial.muted)),
                  const SizedBox(height: 28),
                  TextField(controller: server, keyboardType: TextInputType.url, autocorrect: false, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Adresse du serveur', hintText: 'https://nial.exemple.fr', prefixIcon: Icon(Icons.dns_outlined))),
                  const SizedBox(height: 12),
                  TextField(controller: user, autocorrect: false, textInputAction: TextInputAction.next, autofillHints: const [AutofillHints.username], decoration: const InputDecoration(labelText: 'Identifiant', prefixIcon: Icon(Icons.person_outline))),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pass,
                    obscureText: hidden,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: 'Mot de passe',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(tooltip: hidden ? 'Afficher le mot de passe' : 'Masquer le mot de passe', icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => hidden = !hidden)),
                    ),
                    onSubmitted: (_) => _login(),
                  ),
                  const SizedBox(height: 20),
                  if (error != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(error!, style: const TextStyle(color: Nial.danger))),
                  FilledButton(onPressed: busy ? null : _login, child: busy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Se connecter')),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
