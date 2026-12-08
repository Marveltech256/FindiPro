import 'package:flutter/foundation.dart';
import 'web/website_shell.dart';
import 'package:flutter/material.dart';
import 'services/analytics_service.dart';
import 'services/language_service.dart';
import 'screens/explore/explore_screen.dart';
import 'screens/categories/categories_screen.dart';
import 'screens/messages/messages_screen.dart';
import 'screens/profile/profile_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  static const _tabNames = ['explore', 'categories', 'messages', 'profile'];
  int _index = 0;

  @override
  void initState() {
    super.initState();
    AnalyticsService().logScreenView(_tabNames[_index]);
  }

  void _selectTab(int i) {
    if (i == _index) return;
    setState(() => _index = i);
    if (i >= 0 && i < _tabNames.length) {
      AnalyticsService().logScreenView(_tabNames[i]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const ExploreScreen(),
      const CategoriesScreen(),
      const MessagesScreen(),
      const ProfileScreen()
    ];
    if (kIsWeb) {
      return WebsiteShell(
          index: _index,
          onDestination: _selectTab,
          child: IndexedStack(index: _index, children: pages));
    }
    return ListenableBuilder(
        listenable: LanguageService(),
        builder: (context, _) => Scaffold(
            body: IndexedStack(index: _index, children: pages),
            bottomNavigationBar: NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _selectTab,
                destinations: [
                  NavigationDestination(
                      icon: Icon(Icons.explore_outlined),
                      selectedIcon: Icon(Icons.explore),
                      label: LanguageService().tr('explore')),
                  NavigationDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view_rounded),
                      label: LanguageService().tr('categories')),
                  NavigationDestination(
                      icon: Icon(Icons.chat_bubble_outline),
                      selectedIcon: Icon(Icons.chat_bubble),
                      label: LanguageService().tr('messages')),
                  NavigationDestination(
                      icon: Icon(Icons.person_outline),
                      selectedIcon: Icon(Icons.person),
                      label: LanguageService().tr('profile')),
                ])));
  }
}
