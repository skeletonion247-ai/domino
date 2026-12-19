import 'package:web/web.dart' as web;

/// On the web, `/domino.apk` redirects to the latest published release.
void openApkDownload() {
  web.window.open('/domino.apk', '_blank');
}
