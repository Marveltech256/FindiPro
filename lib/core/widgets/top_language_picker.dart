import 'package:flutter/material.dart';
import '../../services/language_service.dart';
import 'language_selector_sheet.dart';

class TopLanguagePicker extends StatelessWidget {
  final bool isDarkBackground;
  const TopLanguagePicker({super.key, this.isDarkBackground = false});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: LanguageService(),
      builder: (context, _) => IconButton(
          tooltip: LanguageService().tr('select_language'),
          icon: const Icon(Icons.language),
          color: isDarkBackground ? Colors.white : null,
          onPressed: () => LanguageSelectorSheet.show(context)));
}
