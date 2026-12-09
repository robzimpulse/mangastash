// Advanced settings screen: log inspector, database inspector/diagnostics and
// the browser tester. Usage: `AdvancedScreen.create(locator: locator,
// onTapDatabaseViewer: ..., onTapDatabaseDiagnostic: ...)`. The database
// entries are plain callbacks: navigation stays in feature_more (#222). The
// browser tester opens the visible in-app webview through the shared
// `VisibleWebviewGuard` (`guard.track`) so the headless runner never terminates
// the shared Android renderer under it.
import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/core_network.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

class AdvancedScreen extends StatelessWidget {
  final LogBox logBox;
  final HeadlessWebviewUseCase webview;
  final VisibleWebviewGuard guard;
  final VoidCallback? onTapDatabaseViewer;
  final VoidCallback? onTapDatabaseDiagnostic;

  const AdvancedScreen({
    super.key,
    required this.logBox,
    required this.webview,
    required this.guard,
    this.onTapDatabaseViewer,
    this.onTapDatabaseDiagnostic,
  });

  static Widget create({
    required ServiceLocator locator,
    VoidCallback? onTapDatabaseViewer,
    VoidCallback? onTapDatabaseDiagnostic,
  }) {
    return AdvancedScreen(
      logBox: locator(),
      webview: locator(),
      guard: locator(),
      onTapDatabaseViewer: onTapDatabaseViewer,
      onTapDatabaseDiagnostic: onTapDatabaseDiagnostic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldScreen(
      appBar: AppBar(title: const Text('Advanced Screen')),
      body: AdaptivePhysicListView(
        children: [
          ListTile(
            title: const Text('Log Inspector'),
            onTap: () => logBox.dashboard(context: context),
            leading: const SizedBox(
              height: double.infinity,
              child: Icon(Icons.wrap_text),
            ),
            trailing: const Icon(Icons.chevron_right),
          ),
          ListTile(
            title: const Text('Database Inspector'),
            onTap: onTapDatabaseViewer,
            leading: const SizedBox(
              height: double.infinity,
              child: Icon(Icons.storage),
            ),
            trailing: const Icon(Icons.chevron_right),
          ),
          ListTile(
            title: const Text('Database Diagnostic'),
            onTap: onTapDatabaseDiagnostic,
            leading: const SizedBox(
              height: double.infinity,
              child: Icon(Icons.healing),
            ),
            trailing: const Icon(Icons.chevron_right),
          ),
          ExpansionTile(
            title: const Text('Browser Tester'),
            subtitle: const Text('Cloudflare Challenge Tester and Browser'),
            leading: const Icon(Icons.web),
            children: [
              ListTile(
                title: TextField(
                  decoration: const InputDecoration(
                    hintText: 'eg: https://www.google.com',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (text) async {
                    final uri = Uri.tryParse(text);
                    if (uri == null) return;
                    await guard.track(
                      () => logBox.webview(context: context, uri: uri),
                    );
                  },
                ),
                leading: const Icon(Icons.web_asset),
                trailing: const Icon(Icons.chevron_right),
              ),
              ListTile(
                title: const Text('Cloudflare Challenge'),
                leading: const Icon(Icons.cloud_circle),
                onTap: () async {
                  final uri = Uri.tryParse(
                    'https://www.scrapingcourse.com/cloudflare-challenge',
                  );
                  if (uri == null) return;
                  await guard.track(
                    () => logBox.webview(context: context, uri: uri),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
