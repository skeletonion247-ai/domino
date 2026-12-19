import 'apk_download_stub.dart'
    if (dart.library.js_interop) 'apk_download_web.dart' as impl;

/// Opens the Android APK download. No-op on non-web platforms.
void openApkDownload() => impl.openApkDownload();
