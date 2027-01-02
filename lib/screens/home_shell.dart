import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/prayer_reminder.dart';
import 'church_screen.dart';
import 'dashboard_screen.dart';
import 'edit_profile_screen.dart';
import 'family_screen.dart';
import 'giving_screen.dart';
import 'notes_screen.dart';
import 'notification_settings_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'worship_screen.dart';

/// Main areas of the app, in the order of the bottom navigation.
enum Section { home, worship, giving, church, profile }

/// Areas an account can open: pledges belong to a member record, so other users do not get them.
List<Section> sectionsFor(Account account) => [
      for (final s in Section.values)
        if (s != Section.giving || account.isMember) s,
    ];

/// Main app with bottom navigation and a side menu. Tabs are created on first visit and then kept alive.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  /// Opens the side menu from any screen inside the shell.
  static void openMenu(BuildContext context) => context.findAncestorStateOfType<_HomeShellState>()?._scaffold.currentState?.openDrawer();

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _scaffold = GlobalKey<ScaffoldState>();
  Section _current = Section.home;
  final _visited = <Section>{Section.home};

  /// Inner tab to open per section, and a counter that rebuilds the section when the menu asks for another tab.
  final _initialTabs = <Section, int>{};
  final _versions = <Section, int>{};

  static const _labels = <Section, (String, IconData, IconData)>{
    Section.home: ('Home', Icons.home_outlined, Icons.home),
    Section.giving: ('Pledges', Icons.handshake_outlined, Icons.handshake),
    Section.worship: ('Word', Icons.menu_book_outlined, Icons.menu_book),
    Section.church: ('Church', Icons.campaign_outlined, Icons.campaign),
    Section.profile: ('Profile', Icons.person_outline, Icons.person),
  };

  Widget _page(Section s) {
    final key = ValueKey('${s.name}-${_versions[s] ?? 0}');
    final tab = _initialTabs[s] ?? 0;
    return switch (s) {
      Section.home => DashboardScreen(key: key, onOpen: _open),
      Section.giving => GivingScreen(key: key, initialTab: tab),
      Section.worship => WorshipScreen(key: key, initialTab: tab),
      Section.church => ChurchScreen(key: key, initialTab: tab),
      Section.profile => ProfileScreen(key: key),
    };
  }

  /// Closes the menu and shows [section], on inner [tab] when given.
  void _open(Section section, [int? tab]) {
    _scaffold.currentState?.closeDrawer();
    // Rebuilt every time, since the user may have swiped to another tab since it was opened.
    if (tab != null) {
      _initialTabs[section] = tab;
      _versions[section] = (_versions[section] ?? 0) + 1;
    }
    setState(() {
      _current = section;
      _visited.add(section);
    });
  }

  /// Closes the menu, then runs [action] with the shell's context (the menu's own context goes away when it closes).
  void _run(void Function(BuildContext context) action) {
    _scaffold.currentState?.closeDrawer();
    action(context);
  }

  @override
  Widget build(BuildContext context) {
    final sections = sectionsFor(context.watch<Session>().account);
    final index = sections.contains(_current) ? sections.indexOf(_current) : 0;
    return PrayerReminder(child: Scaffold(
      key: _scaffold,
      drawer: _Menu(open: _open, run: _run, current: _current),
      body: IndexedStack(
        index: index,
        children: [for (final s in sections) _visited.contains(s) ? _page(s) : const SizedBox.shrink()],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.outline))),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() {
            _current = sections[i];
            _visited.add(_current);
          }),
          destinations: [
            for (final s in sections)
              NavigationDestination(key: Key('nav-${s.name}'), icon: Icon(_labels[s]!.$2), selectedIcon: Icon(_labels[s]!.$3), label: _labels[s]!.$1),
          ],
        ),
      ),
    ));
  }
}

/// Menu button for the app bar of each main screen.
class MenuButton extends StatelessWidget {
  const MenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(icon: const Icon(Icons.menu), tooltip: 'Menu', onPressed: () => HomeShell.openMenu(context));
  }
}

class _Menu extends StatelessWidget {
  const _Menu({required this.open, required this.run, required this.current});

  final void Function(Section section, [int? tab]) open;
  final void Function(void Function(BuildContext context) action) run;
  final Section current;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final account = session.account;
    final m = session.member;
    final name = session.displayName;
    final photo = asText(m['photo_url']);
    final role = account.role.isNotEmpty ? account.role : asText(m['assigned_role']);
    final scheme = Theme.of(context).colorScheme;
    Widget tile(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1), child: child);
    Widget item(IconData icon, String label, Section section, [int? tab]) => tile(ListTile(
          leading: Icon(icon),
          title: Text(label),
          selected: tab == null && current == section,
          dense: tab != null,
          contentPadding: EdgeInsets.only(left: tab == null ? 16 : 24, right: 16),
          onTap: () => open(section, tab),
        ));
    Widget action(IconData icon, String label, Widget Function() page) => tile(ListTile(
          leading: Icon(icon),
          title: Text(label),
          onTap: () => run((context) => Navigator.push(context, MaterialPageRoute(builder: (_) => page()))),
        ));
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(28, 18, 16, 6),
          child: Text(text.toUpperCase(), style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w700, fontSize: 12.5, letterSpacing: 1)),
        );

    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            decoration: const BoxDecoration(gradient: AppColors.brandGradient),
            padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 24, 20, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(color: AppColors.gold, shape: BoxShape.circle),
                  child: CircleAvatar(
                    radius: 30,
                    backgroundColor: Colors.white,
                    foregroundImage: photo.isEmpty ? null : NetworkImage(photo),
                    child: Text(name.substring(0, 1).toUpperCase(), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.purple)),
                  ),
                ),
                const SizedBox(height: 14),
                Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18)),
                const SizedBox(height: 2),
                if (account.isMember) Text('Member No. ${asText(m['member_no'], '-')}', style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 13.5)),
                if (role.isNotEmpty && role.toLowerCase() != 'member') ...[
                  const SizedBox(height: 7),
                  DecoratedBox(
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      child: Text(role, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          item(Icons.home_outlined, 'Home', Section.home),
          heading('Word of God'),
          for (final (i, t) in WorshipScreen.tabs.indexed) item(t.icon, t.label, Section.worship, i),
          if (account.isMember) ...[
            action(Icons.edit_note, 'My Notes', () => const NotesScreen()),
            heading('My family & church'),
            for (final (i, t) in FamilyScreen.tabsFor(account).indexed)
              tile(ListTile(
                leading: Icon(t.icon),
                title: Text(t.label),
                dense: true,
                contentPadding: const EdgeInsets.only(left: 24, right: 16),
                onTap: () => run((context) => Navigator.push(context, MaterialPageRoute(builder: (_) => FamilyScreen(initialTab: i)))),
              )),
            heading('My pledges & support'),
            for (final (i, t) in GivingScreen.tabs.indexed) item(t.icon, t.label, Section.giving, i),
          ],
          heading('Church'),
          item(Icons.campaign_outlined, 'Announcements', Section.church, 0),
          item(Icons.event_outlined, 'Programs', Section.church, 1),
          item(Icons.health_and_safety_outlined, 'Health Tips', Section.church, 2),
          item(Icons.school_outlined, 'Education Tips', Section.church, 3),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 10), child: Divider()),
          if (account.isMember) ...[
            action(Icons.notifications_outlined, 'Notifications', () => const NotificationsScreen()),
            action(Icons.tune, 'Notification settings', () => const NotificationSettingsScreen()),
          ],
          item(Icons.person_outline, 'My Profile', Section.profile),
          if (account.isMember) action(Icons.edit_outlined, 'Edit profile', () => const EditProfileScreen()),
          action(Icons.lock_reset, 'Change password', () => const ChangePasswordScreen()),
          tile(ListTile(
            leading: Icon(Icons.logout, color: scheme.error),
            title: Text('Sign out', style: TextStyle(color: scheme.error)),
            onTap: () => run((context) => confirmSignOut(context, context.read<Session>())),
          )),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
