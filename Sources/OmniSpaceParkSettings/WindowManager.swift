/// The two applications that would move the windows again. Each has the name that the messages use.
public enum WindowManager: String, CaseIterable, Sendable {
    case omniSpaceWM = "OmniSpaceWM"
    /// The original project, not ours.
    case omniWM = "OmniWM"

    public var bundleIDs: [String] {
        switch self {
        case .omniSpaceWM: ["works.summitcode.omnispacewm"]
        // The second is the one that its developers build.
        case .omniWM: ["com.barut.OmniWM", "com.barut.OmniWM.dev"]
        }
    }
}
