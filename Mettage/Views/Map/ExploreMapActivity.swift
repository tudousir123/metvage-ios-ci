struct ExploreMapActivity {
    let tabActive: Bool
    let sceneActive: Bool
    let appeared: Bool

    var isLive: Bool { tabActive && sceneActive && appeared }

    func liveValue<T>(_ value: @autoclosure () -> T, fallback: T) -> T {
        isLive ? value() : fallback
    }
}
