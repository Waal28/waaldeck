import Foundation

public enum ZshIntegration {
    private static let integrationDirUrl = FileManager.default.temporaryDirectory
        .appendingPathComponent("waaldeck-zsh-integration", isDirectory: true)

    private static let lock = NSLock()
    private static var prepared = false

    private static let zshenvContent = """
    # WaalDeck Zsh Wrapper - .zshenv
    _waaldeck_orig="${WAALDECK_ORIG_ZDOTDIR:-$HOME}"
    if [ -f "$_waaldeck_orig/.zshenv" ]; then
      source "$_waaldeck_orig/.zshenv"
    fi
    """

    private static let zprofileContent = """
    # WaalDeck Zsh Wrapper - .zprofile
    _waaldeck_orig="${WAALDECK_ORIG_ZDOTDIR:-$HOME}"
    if [ -f "$_waaldeck_orig/.zprofile" ]; then
      source "$_waaldeck_orig/.zprofile"
    fi
    """

    private static let zshrcContent = """
    # WaalDeck Zsh Wrapper - .zshrc
    _waaldeck_orig="${WAALDECK_ORIG_ZDOTDIR:-$HOME}"
    export ZDOTDIR="$_waaldeck_orig"
    if [ -f "$_waaldeck_orig/.zshrc" ]; then
      source "$_waaldeck_orig/.zshrc"
    fi

    autoload -Uz add-zsh-hook 2>/dev/null || true
    if (( $+functions[add-zsh-hook] )); then
      __waaldeck_preexec() {
        printf '\\e]777;waaldeck;exec\\a'
      }
      __waaldeck_precmd() {
        local ec=$?
        printf '\\e]777;waaldeck;idle;%s\\a' "$ec"
      }
      add-zsh-hook preexec __waaldeck_preexec
      add-zsh-hook precmd __waaldeck_precmd
    fi
    """

    private static let zloginContent = """
    # WaalDeck Zsh Wrapper - .zlogin
    _waaldeck_orig="${WAALDECK_ORIG_ZDOTDIR:-$HOME}"
    if [ -f "$_waaldeck_orig/.zlogin" ]; then
      source "$_waaldeck_orig/.zlogin"
    fi
    """

    public static func isZshShell(_ shellPath: String) -> Bool {
        URL(fileURLWithPath: shellPath.trimmingCharacters(in: .whitespacesAndNewlines))
            .lastPathComponent == "zsh"
    }

    public static func ensureIntegrationDir() -> String {
        lock.lock()
        defer { lock.unlock() }

        let zshrcUrl = integrationDirUrl.appendingPathComponent(".zshrc")
        if prepared && FileManager.default.fileExists(atPath: zshrcUrl.path) {
            return integrationDirUrl.path
        }

        try? FileManager.default.createDirectory(at: integrationDirUrl, withIntermediateDirectories: true)
        try? zshenvContent.write(to: integrationDirUrl.appendingPathComponent(".zshenv"), atomically: true, encoding: .utf8)
        try? zprofileContent.write(to: integrationDirUrl.appendingPathComponent(".zprofile"), atomically: true, encoding: .utf8)
        try? zshrcContent.write(to: zshrcUrl, atomically: true, encoding: .utf8)
        try? zloginContent.write(to: integrationDirUrl.appendingPathComponent(".zlogin"), atomically: true, encoding: .utf8)
        prepared = true
        return integrationDirUrl.path
    }
}
