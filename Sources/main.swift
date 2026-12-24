import Cocoa

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

#if DOCKPIN_DEV
// Dev builds only: draw the settings window to image files and exit, without starting the app.
if let flag = CommandLine.arguments.firstIndex(of: "--render-settings"),
   CommandLine.arguments.count > flag + 1 {
    let directory = URL(fileURLWithPath: CommandLine.arguments[flag + 1], isDirectory: true)
    let savedLanguage = UserDefaults.standard.object(forKey: Localization.defaultsKey)
    let light = CommandLine.arguments.contains("--light")
    if let index = CommandLine.arguments.firstIndex(of: "--language"),
       CommandLine.arguments.count > index + 1,
       let language = AppLanguage(rawValue: CommandLine.arguments[index + 1]) {
        Localization.shared.preference = language
    }
    MainActor.assumeIsolated {
        SettingsPreviewRenderer.render(to: directory, appearance: light ? .aqua : .darkAqua)
    }
    // Choosing a language is remembered; put back what was there.
    UserDefaults.standard.set(savedLanguage, forKey: Localization.defaultsKey)
    exit(0)
}
#endif

let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
