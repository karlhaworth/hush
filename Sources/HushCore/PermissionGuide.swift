/// Steps for allowing Hush to control a call app on macOS 27.3 and later.
///
/// From 27.3, macOS ignores the request that used to show a dialog and list the app in System Settings,
/// so the user has to add Hush by hand.
public enum PermissionGuide {
    public static func steps(for app: CallApp) -> [String] {
        [
            "Click Open System Settings. It opens System & App Protection Override.",
            "Click + and choose Hush. To find it, click Show Hush in Finder and drag it into the file window.",
            "If Hush is already in the list but this window still says it's waiting, remove it with − and add it again.",
            "When asked, click Choose Apps. Don't bypass system protections: Hush doesn't need that.",
            "Choose \(app.displayName), then set the menu next to it to At Any Time.",
        ]
    }
}
