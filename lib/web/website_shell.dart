import 'package:flutter/material.dart';
import '../core/widgets/findipro_logo.dart';
import '../core/widgets/top_language_picker.dart';

/// Web-only navigation; the native application keeps its bottom navigation.
class WebsiteShell extends StatelessWidget {
  final int index;
  final ValueChanged<int> onDestination;
  final Widget child;
  const WebsiteShell(
      {super.key,
      required this.index,
      required this.onDestination,
      required this.child});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) {
        final wide = size.maxWidth >= 1100;
        const labels = [
          'Find services',
          'Categories',
          'Messages',
          'My account'
        ];
        return Scaffold(
            body: Column(children: [
          Material(
            elevation: 1,
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(
                bottom: false,
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1320),
                        child: Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: wide ? 28 : 16, vertical: 14),
                            child: Row(children: [
                              InkWell(
                                  onTap: () => onDestination(0),
                                  child: const FindiProLogo.full(
                                      width: 145, height: 40)),
                              const Spacer(),
                              if (wide)
                                ...List.generate(
                                    labels.length,
                                    (i) => Padding(
                                        padding:
                                            const EdgeInsets.only(right: 8),
                                        child: TextButton(
                                            onPressed: () => onDestination(i),
                                            style: TextButton.styleFrom(
                                                foregroundColor: index == i
                                                    ? const Color(0xFF0891B2)
                                                    : Theme.of(context)
                                                        .colorScheme
                                                        .onSurface),
                                            child: Text(labels[i])))),
                              const TopLanguagePicker(),
                              if (wide)
                                FilledButton.icon(
                                    onPressed: () => onDestination(3),
                                    icon: const Icon(Icons.add, size: 18),
                                    label: const Text('For professionals')),
                              if (!wide)
                                PopupMenuButton<int>(
                                    tooltip: 'Website navigation',
                                    onSelected: onDestination,
                                    itemBuilder: (_) => List.generate(
                                        labels.length,
                                        (i) => PopupMenuItem(
                                            value: i, child: Text(labels[i])))),
                            ]))))),
          ),
          Expanded(
              child: index == 0
                  ? child
                  : Center(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1100),
                          child: child))),
        ]));
      });
}
