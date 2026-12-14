import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Javna stranica; istu adresu ima i Play Console (play_store/KONZOLA.md).
final privacyPolicyUrl = Uri.parse(
  'https://fourthwave.info/sanko/privatnost.html',
);

/// Otvara politiku privatnosti u pregledaču; ako ne može, pokaže adresu.
Future<void> openPrivacyPolicy(BuildContext context) async {
  var opened = false;
  try {
    opened = await launchUrl(
      privacyPolicyUrl,
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    opened = false;
  }
  if (opened || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Politika privatnosti'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Otvorite ovu adresu u pregledaču:'),
          const SizedBox(height: 12),
          SelectableText(
            '$privacyPolicyUrl',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('U redu'),
        ),
      ],
    ),
  );
}

/// Link na dnu početnih ekrana i prijave.
class PrivacyLink extends StatelessWidget {
  const PrivacyLink({super.key, this.color = Colors.white60});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(foregroundColor: color),
      onPressed: () => openPrivacyPolicy(context),
      // Veličina ide na tekst, jer bi textStyle dugmeta zamijenio font teme.
      child: const Text('Politika privatnosti', style: TextStyle(fontSize: 13)),
    );
  }
}
