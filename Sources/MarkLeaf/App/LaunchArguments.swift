import Foundation
import MarkdownEditor

struct LaunchArguments {
    let file: URL?
    let design: DocumentStyle.Design?
    let appearance: AppSettings.Appearance?

    init(_ arguments: [String]) {
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        func value(of option: String) -> String? {
            arguments.first { $0.hasPrefix(option + "=") }.map { String($0.dropFirst(option.count + 1)) }
        }
        design = value(of: "--design").flatMap(DocumentStyle.Design.init)
        appearance = value(of: "--appearance").flatMap(AppSettings.Appearance.init)
        file = (value(of: "--file") ?? value(after: "--file")).map { URL(fileURLWithPath: $0) }
    }
}

extension AppSettings {
    convenience init(launch: LaunchArguments) {
        // A launch that says how to look must neither depend on what the reader chose nor replace it.
        let isScripted = launch.design != nil || launch.appearance != nil
        self.init(store: isScripted ? nil : .standard)
        if let design = launch.design { self.design = design }
        if let appearance = launch.appearance { self.appearance = appearance }
    }
}
