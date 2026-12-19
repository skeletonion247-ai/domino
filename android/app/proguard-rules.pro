# google_mobile_ads 9.x pulls in WorkManager 2.7.0, whose Room database is
# created through reflection by androidx.startup before Flutter starts.
# R8 strips/renames the generated constructor in release builds, so the app
# crashes on launch with "Failed to create an instance of
# androidx.work.impl.WorkDatabase". Keep it until the plugin ships consumer
# rules: https://github.com/googleads/googleads-mobile-flutter/issues/1532
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }
