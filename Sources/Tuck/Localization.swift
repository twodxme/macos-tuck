import Foundation

/// A user-facing string in the person's language: `key` is the English
/// text, looked up in the app's `<lang>.lproj/Localizable.strings`
/// (Resources/, copied into the app by scripts/build-app.sh). Missing
/// translations fall back to the English key.
func L(_ key: String) -> String {
  Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// A user-facing format string (`%@`, `%d`) in the person's language.
func L(_ format: String, _ args: CVarArg...) -> String {
  String(format: L(format), locale: .current, arguments: args)
}
