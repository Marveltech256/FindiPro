import 'package:flutter/material.dart';
import '../../services/language_service.dart';

class LanguageSelectorSheet extends StatelessWidget {
  const LanguageSelectorSheet({super.key});
  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
      context: context, builder: (_) => const LanguageSelectorSheet());
  @override
  Widget build(BuildContext context) => SafeArea(
      child: ListenableBuilder(
          listenable: LanguageService(),
          builder: (context, _) => SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(LanguageService().tr('select_language'),
                        style: Theme.of(context).textTheme.titleLarge)),
                ...LanguageService().supportedLanguages.map((l) => ListTile(
                    selected: LanguageService().currentCode == l.code,
                    title: Text(l.nativeName),
                    subtitle: Text(l.name),
                    trailing: LanguageService().currentCode == l.code
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () async {
                      try {
                        await LanguageService().setLanguage(l.code);
                        if (context.mounted) Navigator.pop(context);
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                      'Unable to save language. Please retry.')));
                        }
                      }
                    })),
              ]))));
}
