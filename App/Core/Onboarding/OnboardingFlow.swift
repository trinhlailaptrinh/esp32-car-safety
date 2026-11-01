import Foundation
import Observation

nonisolated enum OnboardingStep: Int, CaseIterable, Sendable {
    case intro, permissions, device, place, contacts

    var number: Int { rawValue + 1 }
    var previous: OnboardingStep? { OnboardingStep(rawValue: rawValue - 1) }

    var name: String {
        switch self {
        case .intro: "Giới thiệu"
        case .permissions: "Quyền"
        case .device: "Thiết bị"
        case .place: "Nơi lắp"
        case .contacts: "Người thân"
        }
    }

    var symbol: String {
        switch self {
        case .intro: "gauge.with.dots.needle.33percent"
        case .permissions: "hand.raised"
        case .device: "antenna.radiowaves.left.and.right"
        case .place: "car"
        case .contacts: "person.2"
        }
    }
}

/// Tình hình của bước nối thiết bị.
nonisolated enum DevicePhase: Equatable, Sendable {
    /// Chưa bấm nối. Không tự dò: dò gặp mạch nào là nối mạch đó, kể cả mạch vừa quên.
    case ready
    case searching
    case notFound
    case failed(String)
    case denied
    case unavailable
    case connected
    case simulated
}

/// Mọi nút của luồng đều đi qua `OnboardingFlow.perform`, nên nút nào cũng có việc làm và có test.
nonisolated enum OnboardingAction: Equatable, Sendable {
    case askPermissions
    case proceed
    case retryPlace
    case openSettings
    case search(String)
    case useSimulation
    case finish(String)

    var title: String {
        switch self {
        case .askPermissions: "Cho phép"
        case .proceed: "Tiếp tục"
        case .retryPlace: "Thử lại"
        case .openSettings: "Mở Cài đặt"
        case .search(let title), .finish(let title): title
        case .useSimulation: "Dùng mô phỏng"
        }
    }
}

/// Phần giữa mặt đồng hồ.
nonisolated enum OnboardingDialCenter: Equatable, Sendable {
    case symbol(String)
    /// Mã ghép đôi, kèm cờ vẽ khung nét đứt khi nối lỗi.
    case code(failed: Bool)
    case noDevice
}

/// Chữ của một bước. Giọng như chữ khắc: ít từ.
nonisolated struct OnboardingScreen: Equatable, Sendable {
    var dialTop: String
    var dialCenter: OnboardingDialCenter
    var dialBottom: String
    var title: String
    var message: String
    var isProblem = false
    var note: String?
}

/// Nơi nhớ tiến độ, chỉ hai cờ.
nonisolated struct OnboardingStore {
    private static let finishedKey = "onboarding.finished"
    private static let returningKey = "onboarding.returningToDevice"

    let defaults: UserDefaults

    var finished: Bool {
        get { defaults.bool(forKey: Self.finishedKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.finishedKey) }
    }

    /// Đã quên thiết bị: lần mở sau vào thẳng bước nối, kể cả khi app bị tắt giữa chừng.
    var returningToDevice: Bool {
        get { defaults.bool(forKey: Self.returningKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.returningKey) }
    }
}

/// Máy trạng thái của Bắt đầu lần đầu (mục 17). View chỉ hiện `screen` và gọi `perform`.
@MainActor
@Observable
final class OnboardingFlow {
    /// Trùng `BLE_PASSKEY` trong CarSafety/config.h. iOS tự hỏi mã, app chỉ chỉ dẫn.
    static let pairingCode = "246810"
    /// BluetoothLink dò mãi không dừng, nên quá lâu thì báo để người dùng còn biết kiểm tra nguồn.
    static let searchTimeout: TimeInterval = 30

    private(set) var step: OnboardingStep
    private(set) var isFinished: Bool
    private(set) var bluetooth: PermissionState
    private(set) var notifications: PermissionState = .notAsked
    /// Đang chờ hệ thống hoặc thiết bị trả lời: khoá nút tránh bấm liên tục.
    private(set) var isBusy = false
    private(set) var placeError: String?

    private let monitor: VehicleMonitor
    private let contacts: EmergencyContacts
    private let permissions: any OnboardingPermissions
    private let store: OnboardingStore

    private var searchRequested = false
    private var searchingSince: Date?
    private var lastTick: Date?
    private var chosenHome: Bool?

    /// `skip`: chạy `-mockDevice`, vào thẳng và không ghi là đã xong.
    init(monitor: VehicleMonitor, contacts: EmergencyContacts, permissions: any OnboardingPermissions,
         defaults: UserDefaults, skip: Bool = false) {
        self.monitor = monitor
        self.contacts = contacts
        self.permissions = permissions
        store = OnboardingStore(defaults: defaults)
        isFinished = skip || store.finished
        step = store.returningToDevice ? .device : .intro
        bluetooth = permissions.bluetoothState()
        monitor.onDeviceForgotten = { [weak self] in self?.deviceForgotten() }
    }

    // MARK: - Đọc cho View

    var canGoBack: Bool {
        guard !isBusy, let previous = step.previous else { return false }
        // Quay về sau khi quên thiết bị: các bước trước đã làm rồi
        return !(store.returningToDevice && previous.rawValue < OnboardingStep.device.rawValue)
    }

    var devicePhase: DevicePhase {
        if monitor.isSimulated { return .simulated }
        if monitor.connection == .connected { return .connected }
        if bluetooth == .denied { return .denied }
        if bluetooth == .unavailable { return .unavailable }
        guard searchRequested else { return .ready }
        switch monitor.connection {
        case .connected: return .connected
        case .connecting: return hasTimedOut ? .notFound : .searching
        case .signalLost: return .searching
        case .disconnected(let reason): return .failed(reason)
        case .needsFirmwareUpdate: return .failed("Mạch dùng giao thức khác. Cần cập nhật phần mềm mạch.")
        }
    }

    /// 0...1 của lần dò hiện tại, cho vòng kim giây trên mặt đồng hồ.
    var searchProgress: Double {
        guard devicePhase == .searching, let searchingSince, let lastTick else { return 0 }
        return min(1, lastTick.timeIntervalSince(searchingSince) / Self.searchTimeout)
    }

    var placeHome: Bool { chosenHome ?? monitor.status?.placeHome ?? false }

    var primaryAction: OnboardingAction? {
        switch step {
        case .intro: .proceed
        case .permissions: permissionsAction
        case .device: deviceAction
        case .place: placeError == nil ? .proceed : .retryPlace
        case .contacts: nil  // Nút chính là Thêm người thân của ContactsView
        }
    }

    var secondaryAction: OnboardingAction? {
        switch step {
        case .intro, .place:
            nil
        case .permissions:
            bluetooth == .unavailable ? nil : .useSimulation
        case .device:
            switch devicePhase {
            case .connected: nil
            case .simulated: .search("Nối thiết bị")
            default: .useSimulation
            }
        case .contacts:
            .finish(contacts.contacts.isEmpty ? "Bỏ qua" : "Xong")
        }
    }

    var screen: OnboardingScreen {
        switch step {
        case .intro:
            OnboardingScreen(dialTop: "XE AN TOÀN", dialCenter: .symbol(OnboardingStep.intro.symbol),
                             dialBottom: "KHÍ · RADAR",
                             title: "Theo dõi khí và người trong xe",
                             message: "Thiết bị đo CO, khí cháy và dò người. iPhone nhận số đo qua Bluetooth.",
                             note: "Ngoài tầm Bluetooth, iPhone không nhận được cảnh báo. "
                                 + "Khi đó còi trên thiết bị là lớp báo động cuối.")
        case .permissions:
            bluetooth == .denied ? Self.deniedScreen
                : OnboardingScreen(dialTop: "QUYỀN", dialCenter: .symbol(OnboardingStep.permissions.symbol),
                                   dialBottom: "BLUETOOTH · THÔNG BÁO", title: "Cho phép hai quyền",
                                   message: "Đổi lại được bất cứ lúc nào trong Cài đặt.")
        case .device:
            deviceScreen
        case .place:
            OnboardingScreen(dialTop: "NƠI LẮP", dialCenter: .symbol(placeHome ? "house" : "car"),
                             dialBottom: placeHome ? "NHÀ" : "XE", title: "Thiết bị lắp ở đâu?",
                             message: "Đổi lại được ở tab Thiết bị.", note: placeError)
        case .contacts:
            OnboardingScreen(dialTop: "", dialCenter: .symbol(OnboardingStep.contacts.symbol), dialBottom: "",
                             title: "Người thân", message: "")
        }
    }

    // MARK: - Hành động

    func perform(_ action: OnboardingAction) async {
        switch action {
        case .askPermissions: await askPermissions()
        case .proceed, .retryPlace: await proceed()
        case .openSettings: permissions.openSettings()
        case .search: search()
        case .useSimulation: useSimulation()
        case .finish: finish()
        }
    }

    func back() {
        guard canGoBack, let previous = step.previous else { return }
        placeError = nil
        step = previous
    }

    func choosePlace(home: Bool) {
        chosenHome = home
        placeError = nil
    }

    /// Đã xong thì chạy giám sát ngay; chưa xong thì chờ tới bước nối để hộp hỏi quyền đi kèm lý do.
    func appeared() async {
        if isFinished { monitor.start() }
        await refreshPermissions()
    }

    /// Gọi khi quay lại app: người dùng có thể vừa đổi quyền trong Cài đặt.
    func refreshPermissions() async {
        bluetooth = permissions.bluetoothState()
        notifications = await permissions.notificationState()
    }

    /// Nhịp đều khi đang ở bước nối. Chỉ tính lúc thật sự đang dò: Bluetooth tắt giữa chừng thì đếm lại.
    func tick(now: Date) {
        lastTick = now
        guard searchRequested, monitor.connection == .connecting else {
            searchingSince = nil
            return
        }
        searchingSince = searchingSince ?? now
    }

    // MARK: - Bên trong

    private var hasTimedOut: Bool {
        guard let searchingSince, let lastTick else { return false }
        return lastTick.timeIntervalSince(searchingSince) >= Self.searchTimeout
    }

    private var permissionsAction: OnboardingAction {
        switch bluetooth {
        case .denied: .openSettings
        case .unavailable: .useSimulation
        case .notAsked: .askPermissions
        case .granted: notifications == .notAsked ? .askPermissions : .proceed
        }
    }

    private var deviceAction: OnboardingAction? {
        switch devicePhase {
        case .ready: .search("Nối thiết bị")
        case .searching, .unavailable: nil
        case .notFound: .search("Dò lại")
        case .failed: .search("Thử lại")
        case .denied: .openSettings
        case .connected, .simulated: .proceed
        }
    }

    private static let deniedScreen = OnboardingScreen(
        dialTop: "CHƯA CÓ QUYỀN", dialCenter: .symbol("hand.raised.slash"), dialBottom: "BLUETOOTH",
        title: "Bluetooth bị từ chối", message: "Bật Bluetooth cho Xe An Toàn trong Cài đặt, hoặc dùng mô phỏng.",
        isProblem: true)

    private var deviceScreen: OnboardingScreen {
        let code = Self.pairingCode
        switch devicePhase {
        case .ready:
            return OnboardingScreen(dialTop: "SẴN SÀNG NỐI", dialCenter: .code(failed: false), dialBottom: "MÃ GHÉP ĐÔI",
                                    title: "Nhập mã ghép đôi",
                                    message: "Cắm nguồn thiết bị, để gần iPhone rồi bấm Nối thiết bị. "
                                        + "Khi iPhone hỏi mã, nhập \(code).")
        case .searching:
            return OnboardingScreen(dialTop: "ĐANG DÒ", dialCenter: .code(failed: false), dialBottom: "GIỮ GẦN THIẾT BỊ",
                                    title: "Đang dò thiết bị",
                                    message: "Khi iPhone hỏi mã, nhập \(code) rồi bấm Ghép đôi.")
        case .notFound:
            return OnboardingScreen(dialTop: "XE AN TOÀN", dialCenter: .noDevice, dialBottom: "THIẾT BỊ",
                                    title: "Không thấy thiết bị nào",
                                    message: "Cắm nguồn thiết bị, để gần điện thoại rồi dò lại.", isProblem: true)
        case .failed(let reason):
            return OnboardingScreen(dialTop: "CHƯA NỐI ĐƯỢC", dialCenter: .code(failed: true), dialBottom: "MÃ GHÉP ĐÔI",
                                    title: "Không nối được thiết bị", message: reason, isProblem: true)
        case .denied:
            return Self.deniedScreen
        case .unavailable:
            return OnboardingScreen(dialTop: "KHÔNG CÓ BLUETOOTH",
                                    dialCenter: .symbol("antenna.radiowaves.left.and.right.slash"),
                                    dialBottom: "THIẾT BỊ", title: "Máy này không có Bluetooth",
                                    message: "Hãy dùng mô phỏng để xem thử.", isProblem: true)
        case .connected:
            return OnboardingScreen(dialTop: "ĐÃ NỐI", dialCenter: .symbol("checkmark.circle"), dialBottom: "THIẾT BỊ",
                                    title: "Đã nối thiết bị", message: "Lần sau app tự nối khi ở gần.")
        case .simulated:
            return OnboardingScreen(dialTop: "ĐANG MÔ PHỎNG", dialCenter: .symbol("play.rectangle"),
                                    dialBottom: "THIẾT BỊ", title: "Đang dùng mô phỏng",
                                    message: "Số đo là giả lập, không phải từ thiết bị thật.")
        }
    }

    private func askPermissions() async {
        isBusy = true
        defer { isBusy = false }
        if bluetooth == .notAsked { bluetooth = await permissions.requestBluetooth() }
        if notifications == .notAsked { notifications = await permissions.requestNotifications() }
    }

    private func proceed() async {
        switch step {
        case .intro:
            step = .permissions
        case .permissions:
            guard bluetooth == .granted || monitor.isSimulated else { return }
            if monitor.isSimulated { monitor.start() }
            step = .device
        case .device:
            guard devicePhase == .connected || devicePhase == .simulated else { return }
            step = .place
        case .place:
            await savePlace()
        case .contacts:
            finish()
        }
    }

    private func savePlace() async {
        let home = placeHome
        if monitor.status?.placeHome != home {
            isBusy = true
            defer { isBusy = false }
            do {
                try await monitor.perform(.setPlace(home: home))
            } catch {
                placeError = "Chưa đổi được nơi lắp. Kiểm tra kết nối rồi thử lại."
                return
            }
        }
        placeError = nil
        step = .contacts
    }

    private func search() {
        searchRequested = true
        searchingSince = nil
        monitor.searchForDevice()
    }

    private func useSimulation() {
        monitor.useSimulation()
        monitor.start()  // Lần trước đã chọn mô phỏng thì link đã đúng nhưng chưa chạy
        searchRequested = false
        step = .place
    }

    private func finish() {
        store.finished = true
        store.returningToDevice = false
        isFinished = true
        monitor.start()
    }

    private func deviceForgotten() {
        store.finished = false
        store.returningToDevice = true
        isFinished = false
        searchRequested = false
        searchingSince = nil
        chosenHome = nil
        step = .device
    }
}
