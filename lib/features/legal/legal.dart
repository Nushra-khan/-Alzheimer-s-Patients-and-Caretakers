import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/config/app_config.dart';

enum LegalDocument {
  privacy('Privacy policy', '/legal/privacy', 'assets/legal/privacy.md'),
  terms('Terms of use', '/legal/terms', 'assets/legal/terms.md');

  const LegalDocument(this.title, this.path, this.asset);

  final String title;
  final String path;
  final String asset;
}

/// Fills in the publisher's details, or says clearly that they are missing.
String fillLegalDetails(String text) {
  String value(String configured, String missing) =>
      configured.trim().isEmpty ? missing : configured.trim();
  return text
      .replaceAll(
        '{{PUBLISHER}}',
        value(AppConfig.publisherName, '[publisher name not set]'),
      )
      .replaceAll(
        '{{EMAIL}}',
        value(AppConfig.supportEmail, '[contact email not set]'),
      )
      .replaceAll(
        '{{EFFECTIVE_DATE}}',
        value(AppConfig.legalEffectiveDate, '[date not set]'),
      );
}

/// Shows the privacy policy or terms. The same files are used for the public
/// web pages (tool/build_legal_site.mjs), so the wording always matches.
class LegalScreen extends StatefulWidget {
  const LegalScreen({super.key, required this.document});

  final LegalDocument document;

  @override
  State<LegalScreen> createState() => _LegalScreenState();
}

class _LegalScreenState extends State<LegalScreen> {
  late final Future<String> _text = rootBundle.loadString(
    widget.document.asset,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      appBar: AppBar(
        title: Text(widget.document.title),
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/login'),
        ),
      ),
      body: SafeArea(
        child: FutureBuilder<String>(
          future: _text,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Text('This page could not be opened.'),
              );
            }
            final text = snapshot.data;
            if (text == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                if (!AppConfig.hasLegalDetails) ...[
                  const _DraftNotice(),
                  const SizedBox(height: 12),
                ],
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final line in fillLegalDetails(text).split('\n'))
                        if (line.trim().isNotEmpty) _LegalLine(line.trim()),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DraftNotice extends StatelessWidget {
  const _DraftNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.warningOrangeContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Text(
        'Draft for testing. The publisher and contact details have not been '
        'added yet.',
        style: TextStyle(
          color: AppTheme.warningOrange,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _LegalLine extends StatelessWidget {
  const _LegalLine(this.line);

  final String line;

  @override
  Widget build(BuildContext context) {
    const body = TextStyle(
      fontSize: 16,
      height: 1.5,
      color: AppTheme.textPrimary,
    );
    if (line.startsWith('# ')) {
      return Semantics(
        header: true,
        child: Text(
          line.substring(2),
          style: const TextStyle(
            fontSize: 24,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            color: AppTheme.textPrimary,
          ),
        ),
      );
    }
    if (line.startsWith('## ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Semantics(
          header: true,
          child: Text(
            line.substring(3),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
      );
    }
    if (line.startsWith('- ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(child: Text('•  ', style: body)),
            Expanded(child: Text(line.substring(2), style: body)),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(line, style: body),
    );
  }
}

/// "I agree" with links to both documents. Never ticked in advance.
class LegalConsentCheckbox extends StatelessWidget {
  const LegalConsentCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.errorText,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    // Its own surface, so the tap effect shows on top of the card.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            value: value,
            onChanged: onChanged == null
                ? null
                : (checked) => onChanged(checked ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'I am 18 or older and agree to the Terms of use. I have read the '
              'Privacy policy and agree to Memora using the health information '
              'added to the app as it explains.',
              style: TextStyle(fontSize: 14, color: AppTheme.textPrimary),
            ),
          ),
          Wrap(
            children: [
              for (final document in LegalDocument.values.reversed)
                TextButton(
                  onPressed: () => context.push(document.path),
                  child: Text(document.title),
                ),
            ],
          ),
          if (errorText != null)
            Text(
              errorText!,
              style: const TextStyle(fontSize: 14, color: AppTheme.alertRed),
            ),
        ],
      ),
    );
  }
}

/// Legal, safety and support links, shown in Settings and Profile.
class LegalSection extends StatelessWidget {
  const LegalSection({super.key});

  Future<void> _emailSupport(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri(
          scheme: 'mailto',
          path: AppConfig.supportEmail.trim(),
          query: 'subject=Memora%20support',
        ),
      );
    } catch (_) {
      // No email app. Show the address instead.
    }
    if (!opened) {
      messenger.showSnackBar(
        SnackBar(content: Text('Email us at ${AppConfig.supportEmail.trim()}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String title, VoidCallback onTap) => ListTile(
      leading: Icon(icon, color: AppTheme.primaryColor),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'About and legal',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Memora is not a medical device and does not diagnose, '
                  'treat, cure, or prevent any medical condition. Ask a '
                  'healthcare professional for medical advice. In an '
                  'emergency, call your local emergency number.',
                  style: TextStyle(color: AppTheme.textPrimary),
                ),
              ),
              for (final document in LegalDocument.values) ...[
                const Divider(height: 1),
                row(
                  document == LegalDocument.privacy
                      ? Icons.privacy_tip_outlined
                      : Icons.description_outlined,
                  document.title,
                  () => context.push(document.path),
                ),
              ],
              if (AppConfig.supportEmail.trim().isNotEmpty) ...[
                const Divider(height: 1),
                row(
                  Icons.mail_outline_rounded,
                  'Contact support',
                  () => _emailSupport(context),
                ),
              ],
              const Divider(height: 1),
              row(
                Icons.article_outlined,
                'Open-source licenses',
                () => showLicensePage(
                  context: context,
                  applicationName: 'Memora',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
