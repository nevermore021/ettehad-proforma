/// App version shown in the UI when the update check has no status yet
/// (offline start, failed manifest check, tests).
///
/// Keep in sync with `version:` in `app/pubspec.yaml`; the audit regression
/// test (`test/v3_audit_flutter_regression_test.dart`) parses the pubspec and
/// fails if these constants drift. `UpdateService`/`PackageInfo` remains the
/// runtime source once a check has completed.
const String kAppVersion = '4.2.0';
const int kAppBuild = 7;
