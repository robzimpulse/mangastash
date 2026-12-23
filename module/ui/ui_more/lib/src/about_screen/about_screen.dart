// AboutScreen: app version, project links and open-source licenses (#302).
//
// Usage: `AboutScreen(icon: ..., onOpenLink: ...)` in a route builder; the
// caller opens the links, so this module needs no browser package.
import 'dart:developer';

import 'package:core_environment/core_environment.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

/// The page behind More → About and Settings → About.
class AboutScreen extends StatelessWidget {
  const AboutScreen({
    super.key,
    required this.icon,
    required this.onOpenLink,
  });

  /// The app icon, shown on this page and on the license page.
  final ImageProvider icon;

  /// Opens [Uri] outside the app; gives false when nothing can open it.
  final Future<bool> Function(Uri uri) onOpenLink;

  static const _name = 'Manga Stash';

  static const _repository = 'https://github.com/robzimpulse/mangastash';

  static Widget create({
    required ServiceLocator locator,
    required ImageProvider icon,
    required Future<bool> Function(Uri uri) onOpenLink,
  }) {
    return AboutScreen(icon: icon, onOpenLink: onOpenLink);
  }

  Future<void> _open(BuildContext context, String address) async {
    var isOpen = false;
    try {
      isOpen = await onOpenLink(Uri.parse(address));
    } catch (error) {
      log('open link failed', error: error);
    }
    if (isOpen || !context.mounted) return;
    context.showSnackBar(message: 'Could not open $address');
  }

  Widget _link(
    BuildContext context, {
    required String title,
    String? subtitle,
    required String address,
  }) {
    return ListTile(
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => _open(context, address),
    );
  }

  Widget _icon() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Image(
        image: icon,
        width: 96,
        height: 96,
        excludeFromSemantics: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldScreen(
      appBar: AppBar(
        title: const Text('About'),
      ),
      body: FutureBuilder(
        future: PackageInfo.fromPlatform(),
        builder: (context, snapshot) {
          final info = snapshot.data;
          // Empty on web.
          final build = info?.buildNumber ?? '';
          final version = [
            info?.version ?? '',
            if (build.isNotEmpty) '($build)',
          ].join(' ');
          return AdaptivePhysicListView(
            children: [
              const SizedBox(height: 24),
              Center(child: _icon()),
              const SizedBox(height: 16),
              Text(
                _name,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(version, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              const Divider(height: 1, thickness: 1),
              _link(
                context,
                title: 'Source code',
                subtitle: 'GitHub',
                address: _repository,
              ),
              _link(
                context,
                title: 'Releases',
                address: '$_repository/releases',
              ),
              _link(
                context,
                title: 'Report a problem',
                address: '$_repository/issues/new',
              ),
              const Divider(height: 1, thickness: 1),
              ListTile(
                title: const Text('Open-source licenses'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: _name,
                  applicationVersion: version,
                  applicationIcon: Padding(
                    padding: const EdgeInsets.all(8),
                    child: _icon(),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
