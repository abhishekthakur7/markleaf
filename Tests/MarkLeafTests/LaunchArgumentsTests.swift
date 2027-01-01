import Testing
@testable import MarkLeaf

struct LaunchArgumentsTests {
    @Test(arguments: [
        ["--file", "/tmp/a.md", "--design=editorial", "--appearance=dark"],
        ["--file=/tmp/a.md", "--design=editorial", "--appearance=dark"],
    ])
    func readsTheFileInEitherFormAmongTheOtherOptions(_ options: [String]) {
        let launch = LaunchArguments(["MarkLeaf"] + options)
        #expect(launch.file?.path == "/tmp/a.md")
        #expect(launch.design == .editorial)
        #expect(launch.appearance == .dark)
    }
}
